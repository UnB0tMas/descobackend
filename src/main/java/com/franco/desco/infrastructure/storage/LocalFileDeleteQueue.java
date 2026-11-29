package com.franco.desco.infrastructure.storage;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.time.Instant;
import java.util.Base64;
import java.util.Comparator;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.stream.Stream;

@Component
public class LocalFileDeleteQueue {
    private static final Logger log = LoggerFactory.getLogger(LocalFileDeleteQueue.class);
    private static final long MAX_BACKOFF_SECONDS = 3600L;

    private final LocalBinaryStorage storage;
    private final Path queueDirectory;
    private final org.springframework.jdbc.core.JdbcTemplate jdbc;
    private final org.springframework.transaction.support.TransactionTemplate independent;
    private final AtomicBoolean running = new AtomicBoolean(false);

    public LocalFileDeleteQueue(LocalBinaryStorage storage, LocalStorageProperties properties,
            org.springframework.jdbc.core.JdbcTemplate jdbc,
            org.springframework.transaction.PlatformTransactionManager manager) throws IOException {
        this.jdbc=jdbc;
        this.independent=new org.springframework.transaction.support.TransactionTemplate(manager);
        this.independent.setPropagationBehavior(org.springframework.transaction.TransactionDefinition.PROPAGATION_REQUIRES_NEW);
        this.storage = storage;
        Path root = Path.of(properties.root()).toAbsolutePath().normalize();
        this.queueDirectory = root.resolve(".delete-queue").normalize();
        if (!storage.remote()) Files.createDirectories(queueDirectory);
    }

    public void enqueue(String storageKey) {
        if (storageKey == null || storageKey.isBlank()) return;
        if (storage.remote()) {
            Runnable save = () -> independent.executeWithoutResult(status -> jdbc.update("""
                    MERGE archivo.ColaEliminacionRemota WITH (HOLDLOCK) AS T
                    USING (SELECT HASHBYTES('SHA2_256',CONVERT(nvarchar(900),?)) AS h, CONVERT(nvarchar(900),?) AS k) S
                    ON T.clave_hash=S.h
                    WHEN NOT MATCHED THEN INSERT(clave_hash,clave,siguiente_utc)
                    VALUES(S.h,S.k,DATEADD(second,60,SYSUTCDATETIME()));
                    """, storageKey, storageKey));
            try {
                if (org.springframework.transaction.support.TransactionSynchronizationManager.isSynchronizationActive()) {
                    org.springframework.transaction.support.TransactionSynchronizationManager.registerSynchronization(
                            new org.springframework.transaction.support.TransactionSynchronization() {
                                @Override public void afterCompletion(int status) {
                                    try { save.run(); } catch (RuntimeException ex) { log.error("[STORAGE] No se pudo persistir limpieza remota."); }
                                }
                            });
                } else save.run();
            } catch (RuntimeException ex) { log.error("[STORAGE] No se pudo persistir limpieza remota."); }
            return;
        }
        try {
            Path job = jobPath(storageKey);
            if (!Files.exists(job)) write(job, new Job(storageKey, 0, Instant.now()));
        } catch (IOException exception) {
            log.warn("[STORAGE] No se pudo persistir la eliminación pendiente key={}", storageKey);
        }
    }

    @Scheduled(fixedDelayString = "${app.storage.delete-queue-delay-ms:5000}")
    public void process() {
        if (!storage.enabled()) return; // Mantener las eliminaciones pendientes en SQL.
        if (!running.compareAndSet(false, true)) return;
        if (storage.remote()) {
            try { processRemote(); }
            catch (RuntimeException ex) { log.warn("[STORAGE] Cola remota no disponible."); }
            finally { running.set(false); }
            return;
        }
        try (Stream<Path> stream = Files.list(queueDirectory)) {
            for (Path path : stream
                    .filter(Files::isRegularFile)
                    .filter(value -> value.getFileName().toString().endsWith(".job"))
                    .sorted(Comparator.comparing(Path::toString))
                    .limit(100)
                    .toList()) {
                process(path);
            }
        } catch (IOException exception) {
            log.warn("[STORAGE] No se pudo leer la cola persistente de eliminación.");
        } finally {
            running.set(false);
        }
    }

    @Scheduled(fixedDelayString = "${app.storage.temp-cleanup-delay-ms:3600000}")
    public void cleanupTemporaryFiles() {
        int removed = storage.cleanupTemporaryFiles();
        if (removed > 0) log.info("[STORAGE] Temporales retirados={}", removed);
    }

    private void processRemote() {
        var jobs = jdbc.query("""
                SELECT TOP(50) clave,intentos FROM archivo.ColaEliminacionRemota
                WHERE siguiente_utc<=SYSUTCDATETIME() ORDER BY siguiente_utc
                """, (rs,n) -> new Job(rs.getString(1),rs.getInt(2),Instant.now()));
        for (Job job : jobs) synchronized (StorageKeyLocks.forKey(job.storageKey())) {
            String key=job.storageKey();
            try {
                // Un reintento de carga que ya confirmó su registro tiene prioridad.
                Integer live=jdbc.queryForObject("SELECT COUNT(*) FROM archivo.Archivo WHERE estado=1 AND clave_almacenamiento=?",Integer.class,key);
                if (live == null || live == 0) storage.delete(key);
                jdbc.update("DELETE archivo.ColaEliminacionRemota WHERE clave=?",key);
            } catch (Exception ex) {
                int seconds=(int)Math.min(MAX_BACKOFF_SECONDS, 1L << Math.min(job.attempts()+1,12));
                jdbc.update("UPDATE archivo.ColaEliminacionRemota SET intentos=intentos+1,siguiente_utc=DATEADD(second,?,SYSUTCDATETIME()) WHERE clave=?",seconds,key);
                log.warn("[STORAGE] Eliminación remota pendiente intento={}",job.attempts()+1);
            }
        }
    }

    private void process(Path path) {
        Job job;
        try {
            job = read(path);
        } catch (Exception exception) {
            log.warn("[STORAGE] Trabajo de eliminación inválido file={}", path.getFileName());
            moveCorrupt(path);
            return;
        }

        if (job.nextAttempt().isAfter(Instant.now())) return;

        try {
            storage.delete(job.storageKey());
            Files.deleteIfExists(path);
        } catch (Exception exception) {
            int attempts = job.attempts() + 1;
            long seconds = Math.min(MAX_BACKOFF_SECONDS, 1L << Math.min(attempts, 12));
            try {
                write(path, new Job(job.storageKey(), attempts, Instant.now().plusSeconds(seconds)));
            } catch (IOException persistFailure) {
                log.warn("[STORAGE] No se pudo actualizar el reintento de eliminación key={}", job.storageKey());
            }
            log.warn("[STORAGE] Eliminación local pendiente intento={} key={}", attempts, job.storageKey());
        }
    }

    private Path jobPath(String storageKey) {
        UUID id = UUID.nameUUIDFromBytes(storageKey.getBytes(StandardCharsets.UTF_8));
        return queueDirectory.resolve(id + ".job");
    }

    private void write(Path target, Job job) throws IOException {
        String key = Base64.getUrlEncoder().withoutPadding()
                .encodeToString(job.storageKey().getBytes(StandardCharsets.UTF_8));
        String content = key + "\n" + job.attempts() + "\n" + job.nextAttempt().toEpochMilli() + "\n";
        Path temporary = Files.createTempFile(queueDirectory, ".delete-", ".tmp");
        try {
            Files.writeString(temporary, content, StandardCharsets.UTF_8, StandardOpenOption.TRUNCATE_EXISTING);
            try {
                Files.move(temporary, target, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
            } catch (AtomicMoveNotSupportedException ignored) {
                Files.move(temporary, target, StandardCopyOption.REPLACE_EXISTING);
            }
        } finally {
            Files.deleteIfExists(temporary);
        }
    }

    private Job read(Path path) throws IOException {
        var lines = Files.readAllLines(path, StandardCharsets.UTF_8);
        if (lines.size() < 3) throw new IOException("Trabajo incompleto.");
        String key = new String(Base64.getUrlDecoder().decode(lines.get(0)), StandardCharsets.UTF_8);
        int attempts = Integer.parseInt(lines.get(1));
        Instant next = Instant.ofEpochMilli(Long.parseLong(lines.get(2)));
        return new Job(key, attempts, next);
    }

    private void moveCorrupt(Path path) {
        try {
            Files.move(path, path.resolveSibling(path.getFileName() + ".invalid"), StandardCopyOption.REPLACE_EXISTING);
        } catch (IOException ignored) {
            // Se deja el archivo para inspección manual.
        }
    }

    private record Job(String storageKey, int attempts, Instant nextAttempt) {}
}
