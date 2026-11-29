package com.franco.desco.infrastructure.config;

import org.junit.jupiter.api.Test;
import java.time.Instant;
import static org.assertj.core.api.Assertions.assertThat;

class BootstrapResetNotificationTest {
    @Test void muestraLasCuentasSinExponerHashes() {
        var body = BootstrapResetNotification.render("20261129-02", "DEV", null, Instant.EPOCH, true);
        assertThat(body.html()).contains("Restablecimiento confirmado", "admin", "supervisor_ventas",
                "supervisor_tecnica", "supervisor_almacen", "La clave base no se incluye")
                .doesNotContain("$argon2id", "%s");
        assertThat(body.text()).contains("DEV", "Cambio de contraseña obligatorio");
    }

    @Test void escapaLaClaveTemporalYConservaTextoPlanoDelCorreo() {
        var body = BootstrapResetNotification.render("ID", "PROD", "Temporal<&>123!", Instant.EPOCH, false);
        assertThat(body.html()).contains("Temporal&lt;&amp;&gt;123!").doesNotContain("Temporal<&>123!");
        assertThat(body.text()).contains("Temporal<&>123!", "Administrador: cambio opcional", "Supervisores: cambio obligatorio");
    }
}
