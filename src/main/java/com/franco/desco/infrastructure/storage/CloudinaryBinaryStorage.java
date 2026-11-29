package com.franco.desco.infrastructure.storage;

import com.cloudinary.Cloudinary;
import org.springframework.core.env.Environment;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.core.io.Resource;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

/** Todos los binarios son raw/authenticated: no hay conversión ni URL pública. */
public final class CloudinaryBinaryStorage {
    static final int MAX_BYTES = 10 * 1024 * 1024;
    private final Cloudinary cloud;
    private final String folder;
    private final HttpClient http = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(8))
            .followRedirects(HttpClient.Redirect.NEVER).build();

    public CloudinaryBinaryStorage(Environment env) {
        folder = env.getProperty("app.cloudinary.folder", "desco/prod");
        cloud = new Cloudinary(Map.of("cloud_name", env.getProperty("app.cloudinary.cloud-name", ""),
                "api_key", env.getProperty("app.cloudinary.api-key", ""),
                "api_secret", env.getProperty("app.cloudinary.api-secret", ""), "secure", true));
        if (!folder.matches("[A-Za-z0-9_-]+(?:/[A-Za-z0-9_-]+)*"))
            throw new IllegalArgumentException("Carpeta Cloudinary inválida.");
    }

    String publicId(String key) {
        if (key == null || !key.matches("[A-Za-z0-9_-]+(?:/[A-Za-z0-9_.-]+)+")
                || java.util.Arrays.stream(key.split("/")).anyMatch(x -> x.equals(".") || x.equals("..")))
            throw new IllegalArgumentException("Clave de almacenamiento inválida.");
        return folder + "/" + key;
    }

    private Map<String,Object> options() {
        Map<String,Object> opts = new HashMap<>();
        opts.put("resource_type", "raw");
        opts.put("type", "authenticated");
        opts.put("timeout", 20000);
        return opts;
    }

    public void put(String key, byte[] bytes) throws IOException {
        if (bytes == null || bytes.length == 0 || bytes.length > MAX_BYTES)
            throw new IllegalArgumentException("El archivo supera el límite de 10 MB o está vacío.");
        String id = publicId(key);
        Map<String,Object> opts = options();
        opts.put("public_id", id);
        opts.put("overwrite", true);
        try {
            Map<?,?> result = cloud.uploader().upload(bytes, opts);
            if (!id.equals(result.get("public_id")) || !"raw".equals(result.get("resource_type"))
                    || !"authenticated".equals(result.get("type")))
                throw new IOException("Cloudinary no confirmó el archivo privado.");
        } catch (Exception ex) { throw new IOException("No se pudo almacenar el archivo en Cloudinary."); }
    }

    public Resource read(String key) throws IOException {
        String id = publicId(key);
        Map<String,Object> opts = options();
        opts.put("expires_at", Instant.now().plusSeconds(120).getEpochSecond());
        try {
            URI uri = URI.create(cloud.privateDownload(id, null, opts));
            if (!"https".equals(uri.getScheme()) || !"api.cloudinary.com".equals(uri.getHost()))
                throw new IOException("Destino Cloudinary inválido.");
            var response = http.send(HttpRequest.newBuilder(uri).timeout(Duration.ofSeconds(25)).GET().build(),
                    HttpResponse.BodyHandlers.ofInputStream());
            try (var stream = response.body()) {
                if (response.statusCode() == 404) throw new IllegalArgumentException("El archivo no está disponible.");
                if (response.statusCode() != 200) throw new IOException("Cloudinary HTTP " + response.statusCode());
                byte[] bytes = stream.readNBytes(MAX_BYTES + 1);
                if (bytes.length > MAX_BYTES) throw new IOException("Archivo remoto excede el límite.");
                return new ByteArrayResource(bytes);
            }
        } catch (InterruptedException ex) { Thread.currentThread().interrupt(); throw new IOException("Descarga interrumpida."); }
        catch (IllegalArgumentException ex) { throw ex; }
        catch (Exception ex) { throw new IOException("No se pudo descargar el archivo privado de Cloudinary."); }
    }

    public boolean delete(String key) throws IOException {
        String id = publicId(key);
        try {
            Map<?,?> result = cloud.uploader().destroy(id, options());
            if ("ok".equals(result.get("result"))) return true;
            if ("not found".equals(result.get("result"))) return false;
            throw new IOException("Eliminación no confirmada.");
        } catch (Exception ex) { throw new IOException("No se pudo eliminar el archivo remoto."); }
    }

    /** Prueba completa aislada; la API de listado solo se usa al arrancar. */
    public void probeStartup() throws IOException {
        String prefix = "health/" + UUID.randomUUID() + "/";
        String key = prefix + "diagnostico.txt";
        IOException failure = null;
        String stage = "UPLOAD";
        try {
            byte[] original = "DESCO health v1".getBytes(java.nio.charset.StandardCharsets.UTF_8);
            byte[] updated = "DESCO health v2".getBytes(java.nio.charset.StandardCharsets.UTF_8);
            put(key, original);
            stage = "READ";
            assertContent(key, original);
            stage = "UPDATE";
            put(key, updated);
            stage = "READ_UPDATED";
            assertContent(key, updated);
            stage = "LIST";
            awaitListed(prefix, key, true);
        } catch (Exception ex) {
            failure = new IOException("Cloudinary " + stage + " falló (" + ex.getClass().getSimpleName() + ").", ex);
        } finally {
            try {
                boolean deleted = delete(key);
                if (failure == null && !deleted) throw new IOException("El archivo de prueba no existía al eliminarlo.");
                awaitListed(prefix, key, false);
            } catch (Exception ex) {
                IOException cleanup = new IOException("Cloudinary DELETE/VERIFY falló (" + ex.getClass().getSimpleName() + ").", ex);
                if (failure == null) failure = cleanup;
                else failure.addSuppressed(cleanup);
            }
        }
        if (failure != null) throw failure;
    }

    private void assertContent(String key, byte[] expected) throws IOException {
        try (var in = read(key).getInputStream()) {
            if (!java.util.Arrays.equals(expected, in.readAllBytes())) throw new IOException("Integridad incorrecta.");
        }
    }

    /** Listado restringido al prefijo único de la prueba, nunca al contenido real. */
    private void awaitListed(String prefix, String key, boolean expected) throws Exception {
        for (int attempt = 0; attempt < 4; attempt++) {
            Map<String,Object> opts = options();
            opts.put("prefix", folder + "/" + prefix);
            opts.put("max_results", 10);
            Map<?,?> response = cloud.api().resources(opts);
            Object rows = response.get("resources");
            if (!(rows instanceof java.util.List<?> list)) throw new IOException("Listado inválido.");
            boolean found = list.stream().anyMatch(row -> row instanceof Map<?,?> item
                    && publicId(key).equals(item.get("public_id")));
            if (found == expected) return;
            if (attempt < 3) {
                try { Thread.sleep(1000); }
                catch (InterruptedException ex) { Thread.currentThread().interrupt(); throw ex; }
            }
        }
        throw new IOException("El listado no confirmó el estado esperado.");
    }

    public void probe() throws IOException {
        String key = "health/" + UUID.randomUUID() + ".txt";
        byte[] expected = "DESCO storage health".getBytes(java.nio.charset.StandardCharsets.UTF_8);
        try {
            put(key, expected);
            try (var in = read(key).getInputStream()) {
                if (!java.util.Arrays.equals(expected, in.readAllBytes())) throw new IOException("Integridad incorrecta.");
            }
        } finally { delete(key); }
    }
}
