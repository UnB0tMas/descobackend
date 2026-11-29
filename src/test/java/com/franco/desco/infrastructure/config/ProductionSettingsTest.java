package com.franco.desco.infrastructure.config;

import org.junit.jupiter.api.Test;
import org.springframework.mock.env.MockEnvironment;
import static org.assertj.core.api.Assertions.assertThat;

class ProductionSettingsTest {
    @Test void devRetainsExistingConfiguration() {
        var env=new MockEnvironment().withProperty("app.database.environment","dev").withProperty("app.smtp.enabled","false");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("app.smtp.enabled")).isEqualTo("false");
        assertThat(env.getProperty("app.factiliza.enabled")).isNull();
    }
    @Test void prodCanDisableBothProvidersWithoutBypassingMfa() {
        var env=new MockEnvironment().withProperty("app.database.environment","prod")
                .withProperty("app.brevo.enabled","false").withProperty("app.cloudinary.enabled","false");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("app.smtp.enabled",Boolean.class)).isFalse();
        assertThat(env.getProperty("app.notifications.worker-enabled",Boolean.class)).isFalse();
        assertThat(env.getProperty("app.cloudinary.enabled",Boolean.class)).isFalse();
        assertThat(SmtpMode.from(env).devAutoVerifyOtp()).isFalse();
    }
    @Test void prodSelectsExternalServicesAndRealOtp() {
        var env=new MockEnvironment().withProperty("app.database.environment","prod").withProperty("PORT","10000");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("server.port")).isEqualTo("10000");
        assertThat(env.getProperty("app.smtp.enabled")).isEqualTo("true");
        assertThat(env.getProperty("app.smtp.dev-auto-verify-otp")).isEqualTo("false");
        assertThat(env.getProperty("app.factiliza.enabled")).isEqualTo("true");
        assertThat(env.getProperty("app.email-validation.enabled")).isEqualTo("true");
        assertThat(env.getProperty("spring.mail.port")).isEqualTo("2525");
        assertThat(env.getProperty("app.storage.max-file-bytes",Long.class)).isEqualTo(10485760L);
        assertThat(SmtpMode.from(env).devAutoVerifyOtp()).isFalse();
    }

    @Test void prodIaMatchesPythonAndPublicFrontend() {
        var env = new MockEnvironment().withProperty("app.database.environment", "prod")
                .withProperty("IA_SHARED_SECRET_B64", "ignored")
                .withProperty("app.prod.ia-secret-base64", "test-only")
                .withProperty("app.prod.frontend-url", "http://localhost:4200");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("app.ia.connection.mode")).isEqualTo("external");
        assertThat(env.getProperty("app.ia.connection.secret-base64")).isEqualTo("test-only");
        assertThat(env.getProperty("app.frontend.base-url")).isEqualTo("https://www.rest-v1.win");
        assertThat(env.getProperty("app.cors.allowed-origins")).isEqualTo("https://www.rest-v1.win");
    }

    @Test void prodIaDoesNotUseEnvironmentAsFallback() {
        var env = new MockEnvironment().withProperty("app.database.environment", "prod")
                .withProperty("IA_SHARED_SECRET_B64", "ignored");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("app.ia.connection.secret-base64")).isEmpty();
        assertThat(env.getProperty("app.ia.connection.mode")).isEqualTo("external");
    }

    @Test void prodLocalUsesLocalIaAndKeepsRealOtp() {
        var env=new MockEnvironment().withProperty("app.database.environment","prod")
                .withProperty("app.prod.local-test","true")
                .withProperty("app.database.prod.url","jdbc:sqlserver://localhost:1433;databaseName=DESCO_DBv2")
                .withProperty("app.prod.local-test.email-admin","admin@example.com");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("server.address")).isEqualTo("127.0.0.1");
        assertThat(env.getProperty("app.ia.connection.mode")).isEqualTo("local");
        assertThat(env.getProperty("app.cors.allowed-origins")).isEqualTo("http://localhost:4200,http://127.0.0.1:4200");
        assertThat(env.getProperty("DESCO_BOOTSTRAP_EMAIL_ADMIN")).isEqualTo("admin@example.com");
        assertThat(env.getProperty("app.cloudinary.enabled",Boolean.class)).isTrue();
        assertThat(SmtpMode.from(env).devAutoVerifyOtp()).isFalse();
    }
    @Test void prodLocalRejectsRemoteDatabaseAndRender() {
        var env=new MockEnvironment().withProperty("app.database.environment","prod")
                .withProperty("app.prod.local-test","true")
                .withProperty("app.database.prod.url","jdbc:sqlserver://remote.example:1433;databaseName=DESCO_DBv2");
        org.assertj.core.api.Assertions.assertThatThrownBy(() -> ProductionSettings.prepare(env))
                .isInstanceOf(IllegalStateException.class);
        env.setProperty("app.database.prod.url","jdbc:sqlserver://localhost:1433;databaseName=DESCO_DBv2");
        env.setProperty("RENDER","true");
        org.assertj.core.api.Assertions.assertThatThrownBy(() -> ProductionSettings.prepare(env))
                .isInstanceOf(IllegalStateException.class);
    }
    @Test void bootstrapProductivoNoSeAplicaEnDev() {
        var dev = new MockEnvironment().withProperty("app.database.environment", "dev")
                .withProperty("app.prod.bootstrap.password", "test-value");
        ProductionSettings.prepare(dev);
        assertThat(dev.getProperty("DESCO_BOOTSTRAP_PASSWORD")).isNull();
        var prod = new MockEnvironment().withProperty("app.database.environment", "prod")
                .withProperty("app.prod.bootstrap.password", "test-value")
                .withProperty("app.prod.bootstrap.email-admin", "admin@example.com");
        ProductionSettings.prepare(prod);
        assertThat(prod.getProperty("DESCO_BOOTSTRAP_PASSWORD")).isEqualTo("test-value");
        assertThat(prod.getProperty("DESCO_BOOTSTRAP_EMAIL_ADMIN")).isEqualTo("admin@example.com");
    }
}
