package com.franco.desco.infrastructure.config;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.core.env.Environment;

import java.nio.file.Path;
import java.util.Map;

/** Resuelve una sola contraseña inicial, sin exponerla en los logs. */
public final class InitialBootstrapPassword {
    private static final Logger LOG = LoggerFactory.getLogger(InitialBootstrapPassword.class);
    private static final String KEY = "DESCO_BOOTSTRAP_PASSWORD";

    private InitialBootstrapPassword() { }

    public static String resolve(Environment environment) {
        String configured = environment.getProperty(KEY, "");
        if (!configured.isBlank()) {
            return configured;
        }

        // Solo instalaciones DEV conocidas, con SQL Server local y servidor no expuesto.
        boolean local = !SmtpMode.isProductionProfile(environment)
                && "dev".equalsIgnoreCase(environment.getProperty("app.database.environment", "dev").trim())
                && SmtpMode.isLocalDevelopmentDatabase(environment)
                && SmtpMode.isLoopback(environment.getProperty("server.address", ""));
        boolean prodLocal = SmtpMode.isProductionProfile(environment)
                && environment.getProperty("app.prod.local-test", Boolean.class, false)
                && ProductionSettings.localTestDatabase(environment)
                && SmtpMode.isLoopback(environment.getProperty("server.address", ""))
                && !environment.getProperty("RENDER", Boolean.class, false);
        if (!local && !prodLocal) {
            throw new IllegalStateException("Configure DESCO_BOOTSTRAP_PASSWORD para la primera instalación.");
        }

        Path defaultFile = Path.of(System.getProperty("user.home"), ".desco", prodLocal ? "bootstrap-prod-local.properties" : "bootstrap-dev.properties");
        Path file = Path.of(environment.getProperty(prodLocal ? "app.bootstrap.prod-local-password-file" : "app.bootstrap.dev-password-file", defaultFile.toString()))
                .toAbsolutePath().normalize();
        // 24 bytes aleatorios codificados en Base64 sin relleno: 32 caracteres.
        String password = LocalSecurityKeyStore.load(file, Map.of(KEY, 24)).get(KEY);
        LOG.info("[BOOTSTRAP] Contraseña inicial {} disponible en archivo privado: {}", prodLocal ? "PROD LOCAL" : "DEV", file);
        return password;
    }
}
