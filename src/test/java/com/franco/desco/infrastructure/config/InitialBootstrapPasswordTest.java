package com.franco.desco.infrastructure.config;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.mock.env.MockEnvironment;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class InitialBootstrapPasswordTest {
    @TempDir Path dir;

    private MockEnvironment local() {
        return new MockEnvironment()
                .withProperty("app.database.environment", "dev")
                .withProperty("spring.datasource.url", "jdbc:sqlserver://localhost:1433;databaseName=DESCO_DBv2")
                .withProperty("server.address", "127.0.0.1")
                .withProperty("app.bootstrap.dev-password-file", dir.resolve("bootstrap-dev.properties").toString());
    }

    @Test
    void devGeneraUnaClavePersistenteParaLasCuatroCuentas() throws Exception {
        String first = InitialBootstrapPassword.resolve(local());
        assertThat(Base64.getDecoder().decode(first)).hasSize(24);
        assertThat(InitialBootstrapPassword.resolve(local())).isEqualTo(first);
        assertThat(Files.readString(dir.resolve("bootstrap-dev.properties")))
                .contains("DESCO_BOOTSTRAP_PASSWORD=" + first);
    }

    @Test
    void claveConfiguradaTienePrioridadEnDevYProd() {
        String configured = "Test-only-value#2026";
        assertThat(InitialBootstrapPassword.resolve(local().withProperty("DESCO_BOOTSTRAP_PASSWORD", configured)))
                .isEqualTo(configured);
        assertThat(InitialBootstrapPassword.resolve(local().withProperty("app.database.environment", "prod")
                .withProperty("DESCO_BOOTSTRAP_PASSWORD", configured))).isEqualTo(configured);
        assertThat(dir.resolve("bootstrap-dev.properties")).doesNotExist();
    }

    @Test
    void prodNoGeneraNiReutilizaClaveLocal() {
        InitialBootstrapPassword.resolve(local());
        assertThatThrownBy(() -> InitialBootstrapPassword.resolve(local()
                .withProperty("app.database.environment", "prod")))
                .isInstanceOf(IllegalStateException.class).hasMessageContaining("DESCO_BOOTSTRAP_PASSWORD");
    }

    @Test
    void servidorExpuestoNoGeneraClave() {
        assertThatThrownBy(() -> InitialBootstrapPassword.resolve(local().withProperty("server.address", "0.0.0.0")))
                .isInstanceOf(IllegalStateException.class).hasMessageContaining("DESCO_BOOTSTRAP_PASSWORD");
        assertThat(dir.resolve("bootstrap-dev.properties")).doesNotExist();
    }

    @Test void prodLocalGeneraClaveSeparadaSinReutilizarDev() {
        var env=local().withProperty("app.database.environment","prod")
                .withProperty("app.prod.local-test","true")
                .withProperty("app.database.prod.url","jdbc:sqlserver://localhost:1433;databaseName=DESCO_DBv2")
                .withProperty("app.bootstrap.prod-local-password-file",dir.resolve("bootstrap-prod-local.properties").toString());
        String first=InitialBootstrapPassword.resolve(env);
        assertThat(Base64.getDecoder().decode(first)).hasSize(24);
        assertThat(InitialBootstrapPassword.resolve(env)).isEqualTo(first);
        assertThat(dir.resolve("bootstrap-dev.properties")).doesNotExist();
        assertThat(dir.resolve("bootstrap-prod-local.properties")).exists();
    }
}
