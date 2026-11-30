package com.franco.desco.infrastructure.config;

import com.franco.desco.adapter.out.mail.BrevoHttpClient;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.event.ApplicationEnvironmentPreparedEvent;
import org.springframework.boot.context.event.ApplicationFailedEvent;
import org.springframework.context.ApplicationEvent;
import org.springframework.context.ApplicationListener;
import org.springframework.core.env.Environment;
import java.util.List;
import org.springframework.mail.javamail.JavaMailSenderImpl;
import tools.jackson.databind.json.JsonMapper;
import java.time.Instant;
import java.util.concurrent.atomic.AtomicBoolean;

/** También funciona cuando falla el contexto y todavía no existen beans. */
public final class StartupFailureReporter implements ApplicationListener<ApplicationEvent> {
    private static final Logger LOG = LoggerFactory.getLogger(StartupFailureReporter.class);
    private final AtomicBoolean reported = new AtomicBoolean();
    private Environment env;

    @Override public void onApplicationEvent(ApplicationEvent event) {
        if (event instanceof ApplicationEnvironmentPreparedEvent prepared) {
            env = prepared.getEnvironment();
            if (enabled(env)) DiagnosticErrorBuffer.install();
        } else if (event instanceof ApplicationFailedEvent failed) {
            Environment actual = failed.getApplicationContext() == null ? env : failed.getApplicationContext().getEnvironment();
            if (actual == null) actual = env;
            if (actual == null || !reported.compareAndSet(false, true)) return;
            try {
                if (enabled(actual)) notifyFailure(actual, failed.getException());
            } catch (RuntimeException ex) {
                LOG.warn("[DIAGNOSTIC] Configuración de notificación no disponible ({}).", ex.getClass().getSimpleName());
            }
        }
    }

    private static boolean enabled(Environment env) {
        return SmtpMode.isProductionProfile(env) && env.getProperty("app.brevo.enabled", Boolean.class, false);
    }

    private static void notifyFailure(Environment env, Throwable failure) {
        try {
            String to = env.getProperty("app.diagnostics.recipient", "tresdynx@gmail.com");
            String from = env.getRequiredProperty("app.brevo.sender-email");
            String name = env.getProperty("app.brevo.sender-name", "DESCO");
            StringBuilder body = new StringBuilder();
            for (int i = 0; failure != null && i < 8; i++, failure = failure.getCause()) {
                body.append(failure.getClass().getName());
                var frames = failure.getStackTrace();
                if (frames.length > 0) body.append(" | ").append(frames[0]);
                body.append('\n');
            }
            body.append(DiagnosticErrorBuffer.drain().summary());
            String subject = "[DESCO PROD] Error de arranque";
            var props = new MailProperties(from, name, from, "DESCO", "UOT Sara Sara", from);
            var api = new BrevoHttpClient(env, props, new JsonMapper());
            var rows = List.of(new DiagnosticMailView.Row("Sistema", "DOWN", "Arranque fallido"),
                    new DiagnosticMailView.Row("Base de datos", "NOT_TESTED", "Sin confirmación de diagnóstico"),
                    new DiagnosticMailView.Row("Migraciones Flyway", "NOT_TESTED", "Sin confirmación de diagnóstico"),
                    new DiagnosticMailView.Row("Cloudinary", "NOT_TESTED", "Arranque incompleto"),
                    new DiagnosticMailView.Row("Brevo", "NOT_TESTED", "Este mensaje confirma el canal utilizado"));
            String environment = "PROD" + (env.getProperty("app.prod.local-test", Boolean.class, false) ? " · simulación local" : "");
            if (api.active()) {
                var content = DiagnosticMailView.render("Error de arranque", false, Instant.now(), environment, rows, body.toString(), "API HTTPS");
                api.send(to, subject, content.text(), content.html());
            }
            else {
                var sender = new JavaMailSenderImpl();
                sender.setHost(env.getProperty("app.brevo.smtp-host", "smtp-relay.brevo.com"));
                sender.setPort(env.getProperty("app.brevo.smtp-port", Integer.class, 2525));
                sender.setUsername(env.getRequiredProperty("app.brevo.smtp-user"));
                sender.setPassword(env.getRequiredProperty("app.brevo.smtp-key"));
                sender.setDefaultEncoding("UTF-8");
                var p = sender.getJavaMailProperties();
                p.put("mail.smtp.auth", "true");
                p.put("mail.smtp.starttls.enable", "true");
                p.put("mail.smtp.starttls.required", "true");
                p.put("mail.smtp.ssl.checkserveridentity", "true");
                for (String timeout : new String[]{"connectiontimeout", "timeout", "writetimeout"}) p.put("mail.smtp." + timeout, "10000");
                // Fallback solo si la autenticación falló antes de intentar enviar; evita duplicados.
                boolean connected;
                try { sender.testConnection(); connected = true; }
                catch (Exception ex) { connected = false; }
                if (!connected && !env.getProperty("app.brevo.api-key", "").isBlank()) {
                    var content = DiagnosticMailView.render("Error de arranque", false, Instant.now(), environment, rows, body.toString(), "API HTTPS");
                    api.send(to, subject, content.text(), content.html());
                }
                else if (connected) {
                    var content = DiagnosticMailView.render("Error de arranque", false, Instant.now(), environment, rows, body.toString(), "SMTP");
                    DiagnosticMailView.send(sender, from, name, to, subject, content);
                } else throw new IllegalStateException("SMTP no disponible.");
            }
            LOG.info("[DIAGNOSTIC] Alerta de arranque aceptada por el proveedor.");
        } catch (Exception ex) {
            LOG.warn("[DIAGNOSTIC] No se pudo notificar el fallo de arranque ({}).", ex.getClass().getSimpleName());
        }
    }
}
