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
    @Test void devUsesHuggingFaceByDefaultAndCanSelectLocal() {
        var remote = new MockEnvironment().withProperty("app.database.environment", "dev")
                .withProperty("app.prod.ia-secret-base64", "test-only")
                .withProperty("spring.datasource.url", "jdbc:sqlserver://localhost:1433;databaseName=DESCO_DBv2");
        ProductionSettings.prepare(remote);
        assertThat(remote.getProperty("app.ia.connection.mode")).isEqualTo("external");
        assertThat(remote.getProperty("app.ia.connection.secret-base64")).isEqualTo("test-only");
        assertThat(remote.getProperty("spring.datasource.url")).contains("localhost");
        var local = new MockEnvironment().withProperty("app.database.environment", "dev")
                .withProperty("app.ia.dev.use-huggingface", "false")
                .withProperty("app.prod.ia-secret-base64", "test-only");
        ProductionSettings.prepare(local);
        assertThat(local.getProperty("app.ia.connection.mode")).isEqualTo("local");
        assertThat(local.getProperty("app.ia.connection.secret-base64")).isEmpty();
    }

    @Test void prodIgnoresDevIaFlag() {
        var env = new MockEnvironment().withProperty("app.database.environment", "prod")
                .withProperty("app.ia.dev.use-huggingface", "false")
                .withProperty("app.prod.ia-secret-base64", "test-only");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("app.ia.connection.mode")).isEqualTo("external");
        assertThat(env.getProperty("app.ia.connection.secret-base64")).isEqualTo("test-only");
    }

    @Test void prodCanDisableBothProvidersAndUseExplicitLoginPolicy() {
        var env=new MockEnvironment().withProperty("app.database.environment","prod")
                .withProperty("app.brevo.enabled","false").withProperty("app.cloudinary.enabled","false");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("app.smtp.enabled",Boolean.class)).isFalse();
        assertThat(env.getProperty("app.notifications.worker-enabled",Boolean.class)).isFalse();
        assertThat(env.getProperty("app.cloudinary.enabled",Boolean.class)).isFalse();
        assertThat(SmtpMode.from(env).devAutoVerifyOtp()).isFalse();
        assertThat(SmtpMode.from(env).prodSkipEmailOtp()).isTrue();
    }
    @Test void prodSelectsExternalServicesAndRealOtp() {
        var env=new MockEnvironment().withProperty("app.database.environment","prod").withProperty("PORT","10000")
                .withProperty("app.brevo.enabled", "true")
                .withProperty("app.factiliza.token", "test-only");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("server.port")).isEqualTo("10000");
        assertThat(env.getProperty("app.smtp.enabled")).isEqualTo("true");
        assertThat(env.getProperty("app.smtp.dev-auto-verify-otp")).isEqualTo("false");
        assertThat(env.getProperty("app.factiliza.enabled")).isEqualTo("true");
        assertThat(env.getProperty("app.email-validation.enabled")).isEqualTo("false");
        assertThat(env.getProperty("spring.mail.port")).isEqualTo("2525");
        assertThat(env.getProperty("app.storage.max-file-bytes",Long.class)).isEqualTo(10485760L);
        assertThat(SmtpMode.from(env).devAutoVerifyOtp()).isFalse();
        assertThat(SmtpMode.from(env).prodSkipEmailOtp()).isFalse();
    }

    @Test void prodDefaultOmitsMailAndCanRequireRealOtpAgain() {
        var env = new MockEnvironment().withProperty("app.database.environment", "prod");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("app.smtp.enabled", Boolean.class)).isFalse();
        assertThat(env.getProperty("app.notifications.worker-enabled", Boolean.class)).isFalse();
        assertThat(SmtpMode.from(env).prodSkipEmailOtp()).isTrue();
        var strict = new MockEnvironment().withProperty("app.database.environment", "prod")
                .withProperty("app.prod.skip-email-otp", "false");
        ProductionSettings.prepare(strict);
        assertThat(SmtpMode.from(strict).prodSkipEmailOtp()).isFalse();
    }

    @Test void prodEmailValidationRequiresNonBlankApiKey() {
        for (String key : new String[]{"", "   "}) {
            var env = new MockEnvironment().withProperty("app.database.environment", "prod")
                    .withProperty("app.email-validation.enabled", "true")
                    .withProperty("app.email-validation.api-key", key);
            ProductionSettings.prepare(env);
            assertThat(env.getProperty("app.email-validation.enabled", Boolean.class)).isFalse();
        }
    }

    @Test void prodEmailValidationActivatesAutomaticallyWhenKeyIsConfigured() {
        var env = new MockEnvironment().withProperty("app.database.environment", "prod")
                .withProperty("app.email-validation.enabled", "false")
                .withProperty("app.email-validation.api-key", "test-only");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("app.email-validation.enabled", Boolean.class)).isTrue();
    }

    @Test void devEmailValidationRetainsExplicitSetting() {
        var env = new MockEnvironment().withProperty("app.database.environment", "dev")
                .withProperty("app.email-validation.enabled", "false")
                .withProperty("app.email-validation.api-key", "test-only");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("app.email-validation.enabled", Boolean.class)).isFalse();
    }

    @Test void prodIaMatchesPythonAndPublicFrontend() {
        var env = new MockEnvironment().withProperty("app.database.environment", "prod")
                .withProperty("IA_SHARED_SECRET_B64", "ignored")
                .withProperty("app.prod.ia-secret-base64", "test-only")
                .withProperty("app.prod.frontend-url", "https://www.rest-v1.win")
                .withProperty("app.prod.cors-origins", "https://www.rest-v1.win");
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

    @Test void prodLocalUsesRemoteIaAndKeepsRealOtp() {
        var env=new MockEnvironment().withProperty("app.database.environment","prod")
                .withProperty("app.prod.local-test","true")
                .withProperty("app.database.prod.url","jdbc:sqlserver://localhost:1433;databaseName=DESCO_DBv2")
                .withProperty("app.prod.local-test.email-admin","admin@example.com");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("server.address")).isEqualTo("127.0.0.1");
        assertThat(env.getProperty("app.ia.connection.mode")).isEqualTo("external");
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

    @Test void selectorRechazaPerfilContradictorio() {
        var env = new MockEnvironment().withProperty("app.database.environment", "prod");
        env.setActiveProfiles("dev");
        org.assertj.core.api.Assertions.assertThatThrownBy(() -> ProductionSettings.prepare(env))
                .isInstanceOf(IllegalStateException.class).hasMessageContaining("contradice");
        env.setProperty("app.database.environment", "dev");
        env.setActiveProfiles("prod");
        org.assertj.core.api.Assertions.assertThatThrownBy(() -> ProductionSettings.prepare(env))
                .isInstanceOf(IllegalStateException.class).hasMessageContaining("environment=prod");
    }

    @Test void selectorRechazaValorDesconocido() {
        var env = new MockEnvironment().withProperty("app.database.environment", "otro");
        org.assertj.core.api.Assertions.assertThatThrownBy(() -> ProductionSettings.prepare(env))
                .isInstanceOf(IllegalStateException.class).hasMessageContaining("dev o prod");
    }

    @Test void prodRespetaUrlsConfiguradas() {
        var env = new MockEnvironment().withProperty("app.database.environment", "prod")
                .withProperty("app.prod.frontend-url", "https://desco.example.com")
                .withProperty("app.prod.cors-origins", "https://desco.example.com,https://www.example.com");
        env.setActiveProfiles("prod");
        ProductionSettings.prepare(env);
        assertThat(env.getProperty("app.frontend.base-url")).isEqualTo("https://desco.example.com");
        assertThat(env.getProperty("app.cors.allowed-origins")).isEqualTo("https://desco.example.com,https://www.example.com");
    }

    @Test void propertiesUsaUnSoloSelector() throws Exception {
        var props = new java.util.Properties();
        try (var stream = getClass().getResourceAsStream("/application.properties")) {
            assertThat(stream).isNotNull();
            props.load(new java.io.InputStreamReader(stream, java.nio.charset.StandardCharsets.UTF_8));
        }
        assertThat(props.getProperty("spring.profiles.active")).isEqualTo("${app.database.environment}");
        assertThat(props.getProperty("app.database.environment")).isIn("dev", "prod");
    }
}
