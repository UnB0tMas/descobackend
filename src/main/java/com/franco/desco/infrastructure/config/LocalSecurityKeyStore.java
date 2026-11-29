package com.franco.desco.infrastructure.config;

import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.file.*;
import java.nio.file.attribute.PosixFilePermissions;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Properties;

/** Claves DEV persistentes, separadas de la configuración y del repositorio. */
final class LocalSecurityKeyStore {
    private LocalSecurityKeyStore() { }

    static synchronized Map<String, String> load(Path configuredFile, Map<String, Integer> requested) {
        Path file = configuredFile.toAbsolutePath().normalize();
        Path parent = file.getParent();
        if (parent == null) throw new IllegalStateException("Ruta de claves DEV inválida.");
        try {
            boolean posix = file.getFileSystem().supportedFileAttributeViews().contains("posix");
            if (posix) Files.createDirectories(parent, PosixFilePermissions.asFileAttribute(
                    PosixFilePermissions.fromString("rwx------")));
            else Files.createDirectories(parent);
            if (Files.isSymbolicLink(parent)) throw new IOException("Directorio inválido");
            Path lockFile = parent.resolve(file.getFileName() + ".lock");
            try (var channel = FileChannel.open(lockFile, StandardOpenOption.CREATE, StandardOpenOption.WRITE,
                    LinkOption.NOFOLLOW_LINKS); var lock = channel.lock()) {
                Properties properties = new Properties();
                if (Files.exists(file, LinkOption.NOFOLLOW_LINKS)) {
                    if (!Files.isRegularFile(file, LinkOption.NOFOLLOW_LINKS) || Files.size(file) > 16384) {
                        throw new IOException("Archivo de claves inválido");
                    }
                    try (var reader = Files.newBufferedReader(file)) { properties.load(reader); }
                }
                SecureRandom random = new SecureRandom();
                boolean changed = false;
                Map<String, String> result = new LinkedHashMap<>();
                for (var entry : requested.entrySet()) {
                    String key = entry.getKey();
                    String value = properties.getProperty(key);
                    if (value == null) {
                        byte[] bytes = new byte[entry.getValue()];
                        random.nextBytes(bytes);
                        value = Base64.getEncoder().encodeToString(bytes);
                        properties.setProperty(key, value);
                        changed = true;
                    }
                    SecuritySecrets.decode(value, key, entry.getValue());
                    result.put(key, value);
                }
                if (changed) save(file, parent, properties, posix);
                return result;
            }
        } catch (IOException | IllegalArgumentException ex) {
            throw new IllegalStateException("No se pudo cargar o guardar el archivo privado de claves DEV.", ex);
        }
    }

    private static void save(Path file, Path parent, Properties properties, boolean posix) throws IOException {
        Path temp = posix ? Files.createTempFile(parent, ".security-dev-", ".tmp",
                PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rw-------")))
                : Files.createTempFile(parent, ".security-dev-", ".tmp");
        try {
            try (var writer = Files.newBufferedWriter(temp)) { properties.store(writer, "DESCO DEV - privado"); }
            try (var channel = FileChannel.open(temp, StandardOpenOption.WRITE)) { channel.force(true); }
            try { Files.move(temp, file, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING); }
            catch (AtomicMoveNotSupportedException ex) { Files.move(temp, file, StandardCopyOption.REPLACE_EXISTING); }
        } finally {
            Files.deleteIfExists(temp);
        }
    }
}
