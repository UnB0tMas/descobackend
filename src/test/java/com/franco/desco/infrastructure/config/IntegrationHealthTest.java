package com.franco.desco.infrastructure.config;

import com.franco.desco.adapter.out.mail.BrevoHttpClient;
import com.franco.desco.infrastructure.storage.LocalBinaryStorage;
import org.junit.jupiter.api.Test;
import org.springframework.mock.env.MockEnvironment;
import jakarta.mail.Session;
import jakarta.mail.Part;
import jakarta.mail.Multipart;
import jakarta.mail.internet.MimeMessage;
import org.springframework.jdbc.core.JdbcTemplate;
import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.MigrationInfoService;
import org.flywaydb.core.api.MigrationInfo;
import org.junit.jupiter.api.BeforeEach;
import java.util.Optional;
import java.util.Properties;
import org.springframework.mail.javamail.JavaMailSenderImpl;
import java.io.IOException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

class IntegrationHealthTest {
    private final LocalBinaryStorage storage = mock(LocalBinaryStorage.class);
    private final JavaMailSenderImpl mail = mock(JavaMailSenderImpl.class);
    private final BrevoHttpClient brevo = mock(BrevoHttpClient.class);

    private final JdbcTemplate jdbc = mock(JdbcTemplate.class);
    private final Flyway flyway = mock(Flyway.class);
    @BeforeEach void prepare() {
        when(mail.createMimeMessage()).thenAnswer(invocation -> new MimeMessage(Session.getInstance(new Properties())));
        when(jdbc.queryForObject("SELECT 1", Integer.class)).thenReturn(1);
        var info = mock(MigrationInfoService.class);
        when(flyway.info()).thenReturn(info);
        when(info.pending()).thenReturn(new MigrationInfo[0]);
        when(info.applied()).thenReturn(new MigrationInfo[0]);
    }
    private IntegrationHealth health(MockEnvironment env) {
        var providers = mock(OptionalProviderDiagnostics.class);
        when(providers.factilizaStatus()).thenReturn("DISABLED");
        when(providers.emailStatus()).thenReturn("DISABLED");
        return new IntegrationHealth(env, storage, mail, brevo, jdbc, Optional.of(flyway), providers);
    }
    private static String html(Part part) throws Exception {
        if (part.isMimeType("text/html")) return (String) part.getContent();
        Object content = part.getContent();
        if (content instanceof Multipart multi) {
            for (int i = 0; i < multi.getCount(); i++) {
                String value = html(multi.getBodyPart(i));
                if (!value.isEmpty()) return value;
            }
        }
        return "";
    }

    private MockEnvironment prod() {
        return new MockEnvironment().withProperty("app.database.environment", "prod")
                .withProperty("app.brevo.sender-email", "sender@example.com");
    }

    @Test void prodPruebaCloudinaryAntesDeEnviarYNoDuplicaCorreo() throws Exception {
        DiagnosticErrorBuffer.drain();
        when(storage.enabled()).thenReturn(true);
        var health = health(prod());
        health.onReady(); health.onReady();
        var order = inOrder(storage, mail);
        verify(jdbc).queryForObject("SELECT 1", Integer.class);
        verify(flyway).validate();
        order.verify(storage).probeStartup();
        order.verify(mail).testConnection();
        order.verify(mail).send(any(MimeMessage.class));
        assertThat(health.health().getStatus().getCode()).isEqualTo("UP");
        health.check();
        verify(mail, times(1)).send(any(MimeMessage.class));
    }

    @Test void cloudinaryDownAvisaSinDerribarElBackend() throws Exception {
        DiagnosticErrorBuffer.drain();
        when(storage.enabled()).thenReturn(true);
        doThrow(new IOException("test")).when(storage).probeStartup();
        var health = health(prod());
        health.onReady();
        var message = org.mockito.ArgumentCaptor.forClass(MimeMessage.class);
        verify(mail).send(message.capture());
        assertThat(message.getValue().getSubject()).contains("incidencias");
        message.getValue().saveChanges();
        assertThat(html(message.getValue())).contains("Cloudinary", "DOWN", "Base de datos", "Migraciones Flyway");
        assertThat(health.health().getStatus().getCode()).isEqualTo("DOWN");
    }

    @Test void falloDePruebaCompletaNoSeOcultaConPruebaLigera() throws Exception {
        DiagnosticErrorBuffer.drain();
        when(storage.enabled()).thenReturn(true);
        doThrow(new IOException("test")).when(storage).probeStartup();
        var health = health(prod());
        health.onReady(); health.check();
        verify(storage, times(2)).probeStartup();
        verify(storage, never()).probe();
        assertThat(health.health().getStatus().getCode()).isEqualTo("DOWN");
    }

    @Test void devNoEnviaCorreoNiEjecutaPruebaRemota() throws Exception {
        DiagnosticErrorBuffer.drain();
        when(storage.enabled()).thenReturn(true);
        var health = health(new MockEnvironment());
        health.onReady();
        verify(storage).probe();
        verify(storage, never()).probeStartup();
        verify(mail, never()).send(any(MimeMessage.class));
        verify(mail, never()).createMimeMessage();
    }

    @Test void prodConAmbosProveedoresDesactivadosNoInvocaServicios() throws Exception {
        DiagnosticErrorBuffer.drain();
        when(brevo.disabledInProduction()).thenReturn(true);
        var health = health(prod());
        health.onReady();
        verify(storage, never()).probeStartup();
        verify(mail, never()).send(any(MimeMessage.class));
        verify(mail, never()).createMimeMessage();
        assertThat(health.health().getStatus().getCode()).isEqualTo("UP");
    }

    @Test void fallaBdOValidacionFlywayProduceAlerta() throws Exception {
        DiagnosticErrorBuffer.drain();
        when(storage.enabled()).thenReturn(true);
        when(jdbc.queryForObject("SELECT 1", Integer.class)).thenThrow(new IllegalStateException("test"));
        doThrow(new IllegalStateException("test")).when(flyway).validate();
        var health = health(prod());
        health.onReady();
        var message = org.mockito.ArgumentCaptor.forClass(MimeMessage.class);
        verify(mail).send(message.capture());
        assertThat(message.getValue().getSubject()).contains("incidencias");
        assertThat(health.health().getStatus().getCode()).isEqualTo("DOWN");
    }

    @Test void falloEnvioNoGeneraFalsoUp() {
        DiagnosticErrorBuffer.drain();
        when(storage.enabled()).thenReturn(true);
        doThrow(new org.springframework.mail.MailSendException("test")).when(mail).send(any(MimeMessage.class));
        var health = health(prod());
        health.onReady();
        assertThat(health.health().getStatus().getCode()).isEqualTo("DOWN");
    }
}
