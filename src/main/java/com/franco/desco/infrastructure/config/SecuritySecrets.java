package com.franco.desco.infrastructure.config;

import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.env.MapPropertySource;

import java.nio.file.Path;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Resuelve y verifica las claves antes de abrir la conexión o ejecutar Flyway. */
public final class SecuritySecrets {
    private static final String SOURCE = "desco-security-secrets";
    private record Key(String property, String variable, int bytes) { }
    private static final List<Key> KEYS = List.of(
            new Key("app.security.jwt-secret-base64", "DESCO_JWT_SECRET_BASE64", 64),
            new Key("app.security.otp-hmac-secret-base64", "DESCO_OTP_HMAC_SECRET_BASE64", 32),
            new Key("app.security.device-hmac-secret-base64", "DESCO_DEVICE_HMAC_SECRET_BASE64", 32));

    private SecuritySecrets() { }

    public static void prepare(ConfigurableEnvironment environment) {
        boolean local = !SmtpMode.isProductionProfile(environment)
                && "dev".equalsIgnoreCase(environment.getProperty("app.database.environment", "dev").trim())
                && SmtpMode.isLocalDevelopmentDatabase(environment)
                && SmtpMode.isLoopback(environment.getProperty("server.address", ""));
        Map<String, Object> resolved = new LinkedHashMap<>();
        Map<String, Integer> missing = new LinkedHashMap<>();
        for (Key key : KEYS) {
            String value = environment.getProperty(key.property(), "").strip();
            if (value.isEmpty()) {
                if (!local) throw new IllegalStateException("Falta configurar " + key.variable() + ".");
                missing.put(key.property(), key.bytes());
            } else {
                decode(value, key.variable(), key.bytes());
                resolved.put(key.property(), value);
            }
        }
        if (!missing.isEmpty()) {
            String defaultFile = Path.of(System.getProperty("user.home"), ".desco", "security-dev.properties").toString();
            Map<String, String> stored = LocalSecurityKeyStore.load(
                    Path.of(environment.getProperty("app.security.dev-key-file", defaultFile)), missing);
            for (Key key : KEYS) {
                if (!missing.containsKey(key.property())) continue;
                String value = stored.get(key.property());
                decode(value, key.variable(), key.bytes());
                resolved.put(key.property(), value);
            }
        }
        environment.getPropertySources().addFirst(new MapPropertySource(SOURCE, resolved));
    }

    static byte[] decode(String value, String variable, int minimumBytes) {
        if (value == null || value.isBlank()) {
            throw new IllegalStateException("Falta configurar " + variable + ".");
        }
        final byte[] decoded;
        try {
            decoded = Base64.getDecoder().decode(value.strip());
        } catch (IllegalArgumentException ex) {
            throw new IllegalStateException(variable + " debe contener una clave válida en Base64.");
        }
        if (decoded.length < minimumBytes) {
            throw new IllegalStateException(variable + " requiere al menos " + minimumBytes + " bytes antes de codificar en Base64.");
        }
        return decoded;
    }
}
