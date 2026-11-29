package com.franco.desco.infrastructure.config;

import com.franco.desco.DescoApplication;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.mock.env.MockEnvironment;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class SecuritySecretsTest {
    private static final String JWT = "app.security.jwt-secret-base64";
    private static final String OTP = "app.security.otp-hmac-secret-base64";
    private static final String DEVICE = "app.security.device-hmac-secret-base64";
    @TempDir Path dir;

    private MockEnvironment local() {
        return new MockEnvironment()
                .withProperty("app.database.environment", "dev")
                .withProperty("spring.datasource.url", "jdbc:sqlserver://localhost:1433;databaseName=DESCO_DBv2;encrypt=true")
                .withProperty("app.smtp.enabled", "false")
                .withProperty("app.security.dev-key-file", dir.resolve("keys.properties").toString());
    }

    @Test void devGeneraClavesPersistentesIndependientesYHabilitaOtpLocal() {
        MockEnvironment first = local();
        DescoApplication.prepararEntornoLocal(first);
        SecuritySecrets.prepare(first);
        assertThat(SmtpMode.from(first).devAutoVerifyOtp()).isTrue();
        assertThat(Base64.getDecoder().decode(first.getProperty(JWT))).hasSize(64);
        assertThat(Base64.getDecoder().decode(first.getProperty(OTP))).hasSize(32);
        assertThat(Base64.getDecoder().decode(first.getProperty(DEVICE))).hasSize(32);
        assertThat(first.getProperty(OTP)).isNotEqualTo(first.getProperty(DEVICE));
        MockEnvironment second = local();
        DescoApplication.prepararEntornoLocal(second);
        SecuritySecrets.prepare(second);
        for (String key : new String[]{JWT, OTP, DEVICE}) {
            assertThat(second.getProperty(key)).isEqualTo(first.getProperty(key));
        }
    }

    @Test void prodNoGeneraClavesNiUsaArchivoDev() {
        MockEnvironment env = local().withProperty("app.database.environment", "prod");
        assertThatThrownBy(() -> SecuritySecrets.prepare(env)).isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("DESCO_JWT_SECRET_BASE64");
        assertThat(Files.exists(dir.resolve("keys.properties"))).isFalse();
    }

    @Test void prodAceptaClavesExternasValidasYRechazaHmacInvalido() {
        MockEnvironment env = local().withProperty("app.database.environment", "prod")
                .withProperty(JWT, Base64.getEncoder().encodeToString(new byte[64]))
                .withProperty(OTP, "${DESCO_OTP_HMAC_SECRET_BASE64}")
                .withProperty(DEVICE, Base64.getEncoder().encodeToString(new byte[32]));
        // El placeholder sin valor puede fallar en la resolución de Spring antes de validar Base64.
        assertThatThrownBy(() -> SecuritySecrets.prepare(env)).isInstanceOf(RuntimeException.class);
        env.setProperty(OTP, Base64.getEncoder().encodeToString(new byte[32]));
        SecuritySecrets.prepare(env);
        assertThat(Files.exists(dir.resolve("keys.properties"))).isFalse();
    }

    @Test void claveInvalidaNoSeSustituyeSilenciosamente() {
        MockEnvironment env = local().withProperty(JWT, "$clave-invalida");
        DescoApplication.prepararEntornoLocal(env);
        assertThatThrownBy(() -> SecuritySecrets.prepare(env)).isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("DESCO_JWT_SECRET_BASE64").hasMessageContaining("Base64");
    }

    @Test void servidorExpuestoNoRecibeClavesDev() {
        MockEnvironment env = local().withProperty("server.address", "0.0.0.0");
        assertThatThrownBy(() -> SecuritySecrets.prepare(env)).isInstanceOf(IllegalStateException.class);
        assertThat(Files.exists(dir.resolve("keys.properties"))).isFalse();
    }

    @Test void perfilProductivoNoPuedeArrancarConConexionDev() {
        MockEnvironment env = local();
        env.setActiveProfiles("prod");
        assertThatThrownBy(() -> DescoApplication.prepararConexionBaseDatos(env))
                .isInstanceOf(IllegalStateException.class).hasMessageContaining("environment=prod");
    }
}
