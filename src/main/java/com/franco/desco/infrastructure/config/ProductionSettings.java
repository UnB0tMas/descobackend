package com.franco.desco.infrastructure.config;

import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.env.MapPropertySource;
import java.util.LinkedHashMap;
import java.util.Map;

/** Un solo application.properties. La selección de PROD ocurre antes de crear beans. */
public final class ProductionSettings {
    private ProductionSettings() {}

    public static void prepare(ConfigurableEnvironment env) {
        String ambiente = env.getProperty("app.database.environment", "dev").trim();
        if (!"dev".equals(ambiente) && !"prod".equals(ambiente)) {
            throw new IllegalStateException("app.database.environment debe ser dev o prod.");
        }
        // Spring resuelve el perfil desde el selector. Rechazar overrides contradictorios
        // de IntelliJ, argumentos o propiedades externas antes de abrir la conexión JDBC.
        boolean perfilDev = java.util.Arrays.stream(env.getActiveProfiles())
                .anyMatch("dev"::equalsIgnoreCase);
        if ("prod".equals(ambiente) && perfilDev) {
            throw new IllegalStateException("El perfil dev contradice app.database.environment=prod; quite el override de spring.profiles.active.");
        }
        if (!SmtpMode.isProductionProfile(env)) {
            boolean remote = env.getProperty("app.ia.dev.use-huggingface", Boolean.class, true);
            Map<String,Object> ia = new LinkedHashMap<>();
            configureIa(env, ia, remote);
            env.getPropertySources().addFirst(new MapPropertySource("desco-development-ia", ia));
            return;
        }
        if (!"prod".equals(ambiente)) {
            throw new IllegalStateException("El perfil productivo requiere app.database.environment=prod; quite el override de spring.profiles.active.");
        }
        boolean localTest = env.getProperty("app.prod.local-test", Boolean.class, false);
        if (localTest && (!localTestDatabase(env) || env.getProperty("RENDER", Boolean.class, false))) {
            throw new IllegalStateException("La simulación PROD exige SQL Server local y no se admite en Render.");
        }
        Map<String,Object> p = new LinkedHashMap<>();
        p.put("server.address", localTest ? "127.0.0.1" : "0.0.0.0");
        p.put("server.port", env.getProperty("PORT", "8080"));
        p.put("server.forward-headers-strategy", "framework");
        p.put("app.security.issuer", localTest ? "http://localhost:8080" : "https://api.rest-v1.win");
        p.put("app.factiliza.enabled", Boolean.toString(!env.getProperty("app.factiliza.token", "").isBlank()));
        p.put("app.factiliza.debug-logging", "false");
        // En PROD se valida únicamente cuando hay una clave de AbstractAPI configurada.
        boolean emailValidationEnabled = !env.getProperty("app.email-validation.api-key", "").isBlank();
        p.put("app.email-validation.enabled", Boolean.toString(emailValidationEnabled));
        // El flag de Docker controla todos los transportes de Brevo. El modo de login sin correo es exclusivo de PROD.
        boolean brevoEnabled = env.getProperty("app.brevo.enabled", Boolean.class, false);
        boolean cloudEnabled = env.getProperty("app.cloudinary.enabled", Boolean.class, true);
        p.put("app.brevo.enabled", brevoEnabled);
        p.put("app.cloudinary.enabled", cloudEnabled);
        p.put("app.smtp.enabled", brevoEnabled);
        if (!brevoEnabled) p.put("app.notifications.worker-enabled", false);
        p.put("app.smtp.dev-auto-verify-otp", "false");
        p.put("app.prod.skip-email-otp", !brevoEnabled && env.getProperty("app.prod.skip-email-otp", Boolean.class, true));
        p.put("desco.demo.pos.enabled", "false");
        p.put("spring.mail.host", env.getProperty("app.brevo.smtp-host", "smtp-relay.brevo.com"));
        p.put("spring.mail.port", env.getProperty("app.brevo.smtp-port", "2525"));
        p.put("spring.mail.username", env.getProperty("app.brevo.smtp-user", ""));
        p.put("spring.mail.password", env.getProperty("app.brevo.smtp-key", ""));
        p.put("spring.mail.properties.mail.smtp.ssl.trust", "smtp-relay.brevo.com");
        p.put("spring.mail.properties.mail.smtp.ssl.checkserveridentity", "true");
        p.put("spring.mail.properties.mail.smtp.auth", "true");
        p.put("spring.mail.properties.mail.smtp.starttls.enable", "true");
        p.put("spring.mail.properties.mail.smtp.starttls.required", "true");
        p.put("spring.mail.test-connection", "false");
        p.put("app.mail.from", env.getProperty("app.brevo.sender-email", ""));
        p.put("app.mail.from-name", env.getProperty("app.brevo.sender-name", "DESCO"));
        p.put("app.storage.max-file-bytes", 10L * 1024 * 1024);
        p.put("management.health.mail.enabled", "false");
        p.put("management.endpoint.health.probes.enabled", "true");
        // Correo/Cloudinary pueden fallar sin que Render reinicie el proceso.
        p.put("management.endpoint.health.group.readiness.include", "readinessState,db");
        p.put("management.endpoint.health.group.integrations.include", "descoIntegrations");
        // Las URLs PROD se configuran en application.properties; la simulación conserva localhost.
        String frontend = localTest ? "http://localhost:4200"
                : env.getProperty("app.prod.frontend-url", "https://www.rest-v1.win").strip();
        p.put("app.frontend.base-url", frontend);
        p.put("app.cors.allowed-origins", localTest ? "http://localhost:4200,http://127.0.0.1:4200"
                : env.getProperty("app.prod.cors-origins", frontend).strip());
        // PROD siempre usa el servicio remoto, incluso en simulación local.
        configureIa(env, p, true);
        if (!localTest) {
            // Credenciales iniciales exclusivas de PROD: DEV no hereda estos valores.
            String password = env.getProperty("app.prod.bootstrap.password", "").trim();
            if (!password.isEmpty()) p.put("DESCO_BOOTSTRAP_PASSWORD", password);
            for (String account : new String[]{"ADMIN", "VENTAS", "TECNICA", "ALMACEN"}) {
                String email = env.getProperty("app.prod.bootstrap.email-" + account.toLowerCase(java.util.Locale.ROOT), "").trim();
                if (!email.isEmpty()) p.put("DESCO_BOOTSTRAP_EMAIL_" + account, email);
            }
        }
        if (localTest) {
            // Los alias de prueba nunca se trasladan automáticamente al bootstrap de Render.
            for (String account : new String[]{"ADMIN", "VENTAS", "TECNICA", "ALMACEN"}) {
                String email = env.getProperty("app.prod.local-test.email-" + account.toLowerCase(java.util.Locale.ROOT), "");
                p.put("DESCO_BOOTSTRAP_EMAIL_" + account, email);
            }
        }
        env.getPropertySources().addFirst(new MapPropertySource("desco-production-settings", p));
    }

    private static void configureIa(ConfigurableEnvironment env, Map<String,Object> properties, boolean remote) {
        properties.put("app.ia.connection.mode", remote ? "external" : "local");
        properties.put("app.ia.connection.secret-base64", remote
                ? env.getProperty("app.prod.ia-secret-base64", "").strip() : "");
    }

    static boolean localTestDatabase(org.springframework.core.env.Environment env) {
        String url = env.getProperty("app.database.prod.url", "").trim();
        // Autorizar exclusivamente el destino de la prueba, sin parámetros alternativos de servidor.
        String[] parts = url.split(";");
        if (!parts[0].matches("(?i)jdbc:sqlserver://(?:localhost|127\\.0\\.0\\.1):1433")) return false;
        long databases = java.util.Arrays.stream(parts).skip(1).map(String::trim)
                .filter(v -> v.toLowerCase(java.util.Locale.ROOT).startsWith("databasename=")).count();
        return databases == 1 && java.util.Arrays.stream(parts).skip(1).map(String::trim)
                .anyMatch(v -> v.equalsIgnoreCase("databaseName=DESCO_DBv2"))
                && java.util.Arrays.stream(parts).skip(1).map(String::trim)
                .noneMatch(v -> v.matches("(?i)^(serverName|portNumber|instanceName|database|failoverPartner)\\s*=.*"));
    }
}
