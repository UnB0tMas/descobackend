package com.franco.desco.application.planta.ia;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.nio.file.attribute.PosixFilePermissions;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.Base64;

/** Clave independiente del JWT de DESCO. Solo Spring provisiona el archivo local. */
public final class IaConnectionKey {
    private final String mode;
    private final Path file;
    private final String externalSecret;

    public IaConnectionKey(String mode, Path file, String externalSecret) {
        this.mode = mode;
        this.file = file.toAbsolutePath().normalize();
        this.externalSecret = externalSecret;
    }

    public String mode() {
        return mode;
    }

    public synchronized byte[] load() {
        try {
            if ("external".equals(mode)) return decode(externalSecret);
            if (!"local".equals(mode)) throw new IllegalStateException("Modo IA inválido");
            if (!Files.exists(file, LinkOption.NOFOLLOW_LINKS)) provision();
            if (!Files.isRegularFile(file, LinkOption.NOFOLLOW_LINKS) || Files.size(file) > 4096)
                throw new IllegalStateException("Archivo de conexión IA inválido");
            return decode(Files.readString(file, StandardCharsets.US_ASCII).strip());
        } catch (IOException | IllegalArgumentException ex) {
            throw new IllegalStateException("Configuración de conexión IA inválida", ex);
        }
    }

    private static byte[] decode(String value) {
        byte[] key = Base64.getDecoder().decode(value.strip());
        if (key.length < 32) throw new IllegalStateException("Clave IA ausente o insuficiente");
        return key;
    }

    private void provision() throws IOException {
        Path parent = file.getParent();
        boolean posix = parent.getFileSystem().supportedFileAttributeViews().contains("posix");
        if (posix) Files.createDirectories(parent, PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")));
        else Files.createDirectories(parent);
        if (Files.isSymbolicLink(parent)) throw new IOException("Directorio IA no válido");
        Path lockFile = parent.resolve(file.getFileName() + ".lock");
        try (var channel = FileChannel.open(lockFile, StandardOpenOption.CREATE, StandardOpenOption.WRITE, LinkOption.NOFOLLOW_LINKS);
             var lock = channel.lock()) {
            if (Files.exists(file, LinkOption.NOFOLLOW_LINKS)) return;
            byte[] secret = new byte[32];
            new SecureRandom().nextBytes(secret);
            Path temp = posix
                    ? Files.createTempFile(parent, ".ia-", ".tmp", PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rw-------")))
                    : Files.createTempFile(parent, ".ia-", ".tmp");
            try {
                Files.writeString(temp, Base64.getEncoder().encodeToString(secret), StandardCharsets.US_ASCII);
                try (var output = FileChannel.open(temp, StandardOpenOption.WRITE)) { output.force(true); }
                try { Files.move(temp, file, StandardCopyOption.ATOMIC_MOVE); }
                catch (AtomicMoveNotSupportedException ex) { Files.move(temp, file); }
            } finally {
                Files.deleteIfExists(temp);
            }
        }
    }

    public byte[] mac(String kind, String payload) {
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(load(), "HmacSHA256"));
            return mac.doFinal((kind + "." + payload).getBytes(StandardCharsets.US_ASCII));
        } catch (GeneralSecurityException ex) {
            throw new IllegalStateException("Firma IA no disponible", ex);
        }
    }
}
