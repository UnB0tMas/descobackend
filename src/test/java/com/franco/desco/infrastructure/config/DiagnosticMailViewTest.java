package com.franco.desco.infrastructure.config;

import org.junit.jupiter.api.Test;
import java.time.Instant;
import java.util.List;
import static org.assertj.core.api.Assertions.assertThat;

class DiagnosticMailViewTest {
    @Test void fechaPeruYEscapadoHtml() {
        var content = DiagnosticMailView.render("Alerta", false, Instant.parse("2026-11-29T17:43:47Z"),
                "PROD", List.of(new DiagnosticMailView.Row("Base de datos", "DOWN", "<error>")), "<script>\n&", "SMTP");
        assertThat(content.html()).contains("29/11/2026 · 12:43:47", "&lt;error&gt;", "&lt;script&gt;<br>&amp;")
                .doesNotContain("<script>");
        assertThat(content.text()).contains("Base de datos: DOWN", "12:43:47");
    }
    @Test void resumenUpSinDetallesRedundantes() {
        var content = DiagnosticMailView.render("Sistema levantado correctamente", true,
                Instant.parse("2026-11-29T17:43:47Z"), "PROD",
                List.of(new DiagnosticMailView.Row("Base de datos", "UP", "detalle no visible")), "", "SMTP");
        assertThat(content.html()).contains("#1a3a5c", "Base de datos", "UP", "Ninguna")
                .doesNotContain("detalle no visible");
        assertThat(content.text()).doesNotContain("detalle no visible");
    }
}
