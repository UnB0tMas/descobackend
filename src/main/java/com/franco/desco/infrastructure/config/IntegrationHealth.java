package com.franco.desco.infrastructure.config;

import com.franco.desco.adapter.out.mail.BrevoHttpClient;
import com.franco.desco.infrastructure.storage.LocalBinaryStorage;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.boot.health.contributor.Health;
import org.springframework.boot.health.contributor.HealthIndicator;
import org.springframework.context.event.EventListener;
import org.springframework.core.env.Environment;
import org.springframework.jdbc.core.JdbcTemplate;
import org.flywaydb.core.Flyway;
import java.util.List;
import java.util.Optional;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.mail.javamail.JavaMailSenderImpl;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import java.time.Instant;

@Component("descoIntegrations")
public final class IntegrationHealth implements HealthIndicator {
    private static final Logger LOG = LoggerFactory.getLogger(IntegrationHealth.class);
    private final Environment env;
    private final OptionalProviderDiagnostics providers;
    private final LocalBinaryStorage storage;
    private final JavaMailSender mail;
    private final BrevoHttpClient brevo;
    private final JdbcTemplate jdbc;
    private final Optional<Flyway> flyway;
    private String migrationStatus = "NOT_TESTED";
    private String migrationDetail = "Validación pendiente";
    private volatile Health cached = Health.unknown().build();
    private boolean ready;
    private boolean fullStorageVerified;
    private String lastSignature = "";
    private String lastDelivery = "NOT_TESTED";

    public IntegrationHealth(Environment env, LocalBinaryStorage storage, JavaMailSender mail, BrevoHttpClient brevo,
                             JdbcTemplate jdbc, Optional<Flyway> flyway, OptionalProviderDiagnostics providers) {
        this.env = env; this.storage = storage; this.mail = mail; this.brevo = brevo; this.jdbc = jdbc; this.flyway = flyway; this.providers = providers;
    }

    /** Spring publica este evento después de todos los ApplicationRunner (incluido bootstrap). */
    @EventListener(ApplicationReadyEvent.class)
    public synchronized void onReady() {
        if (ready) return;
        check(true);
        ready = true;
    }

    @Scheduled(initialDelay = 900000, fixedDelay = 900000)
    public synchronized void check() {
        if (ready) check(false);
    }

    private void check(boolean startup) {
        boolean prod = SmtpMode.isProductionProfile(env);
        boolean mailEnabled = prod && !brevo.disabledInProduction();
        boolean storageEnabled = storage.enabled();
        String storageStatus = storageEnabled ? "UP" : "DISABLED";
        String storageDetail = storageEnabled ? "OK" : "OMITIDO";
        String smtp = "DISABLED", api = "DISABLED";
        boolean selectedApi = mailEnabled && brevo.active();
        String channel = prod ? (mailEnabled ? (selectedApi ? "api" : "smtp") : "disabled") : "dev";

        String db = "NOT_TESTED", dbDetail = "No comprobada en este diagnóstico";
        if (prod) {
            try {
                if (!Integer.valueOf(1).equals(jdbc.queryForObject("SELECT 1", Integer.class)))
                    throw new IllegalStateException("Respuesta inesperada");
                db = "UP"; dbDetail = "Conexión SQL Server y consulta SELECT 1 correctas";
            } catch (Exception ex) {
                db = "DOWN"; dbDetail = "Error de conexión/consulta (" + ex.getClass().getSimpleName() + ")";
            }
            if (flyway.isEmpty()) {
                migrationStatus = "DISABLED"; migrationDetail = "Flyway no configurado";
            } else if (startup || !"UP".equals(migrationStatus)) {
                try {
                    Flyway engine = flyway.orElseThrow();
                    engine.validate();
                    var info = engine.info();
                    if (info.pending().length != 0) throw new IllegalStateException("Migraciones pendientes");
                    var current = info.current();
                    migrationStatus = "UP";
                    migrationDetail = info.applied().length + " migraciones aplicadas y validadas; versión "
                            + (current == null || current.getVersion() == null ? "sin versión" : current.getVersion())
                            + "; 0 pendientes";
                } catch (Exception ex) {
                    migrationStatus = "DOWN"; migrationDetail = "Validación Flyway fallida (" + ex.getClass().getSimpleName() + ")";
                }
            }
        }
        boolean databaseOk = !prod || "UP".equals(db);
        boolean migrationsOk = !prod || !"DOWN".equals(migrationStatus);
        if (storageEnabled) {
            try {
                if (prod && (startup || !fullStorageVerified)) {
                    storage.probeStartup();
                    fullStorageVerified = true;
                    storageDetail = "Carga, lectura, edición, listado y eliminación verificados";
                } else {
                    storage.probe();
                    storageDetail = prod ? "Carga, lectura y eliminación: OK; edición y listado verificados previamente" : "Prueba local correcta";
                }
            } catch (Exception ex) {
                storageStatus = "DOWN";
                fullStorageVerified = false;
                storageDetail = storageFailure(ex);
                LOG.error("[HEALTH] Almacenamiento {} DOWN: {}", prod ? "Cloudinary" : "local", storageDetail);
            }
        }
        if (mailEnabled) {
            if (!selectedApi) {
                try {
                    if (!(mail instanceof JavaMailSenderImpl sender)) throw new IllegalStateException("SMTP sender no disponible");
                    sender.testConnection(); smtp = "UP";
                } catch (Exception ex) {
                    smtp = "DOWN";
                    LOG.warn("[HEALTH] Brevo SMTP DOWN: verificar IP, clave, TLS y puerto ({})", ex.getClass().getSimpleName());
                }
            }
            if (!env.getProperty("app.brevo.api-key", "").isBlank()) {
                try {
                    int status = brevo.probe();
                    api = status >= 200 && status < 300 ? "UP" : "HTTP_" + status;
                } catch (Exception ex) { api = "DOWN"; }
            } else if (selectedApi) api = "NOT_CONFIGURED";
        }
        boolean selectedOk = !mailEnabled || ((selectedApi ? "UP".equals(api) : "UP".equals(smtp))
                && !env.getProperty("app.brevo.sender-email", "").isBlank());
        String factiliza = providers.factilizaStatus();
        String emailValidation = providers.emailStatus();
        boolean optionalOk = !"DOWN".equals(factiliza) && !"DOWN".equals(emailValidation)
                && !"RECOVERING".equals(emailValidation);
        String signature = factiliza + "/" + emailValidation + "/" + db + "/" + migrationStatus + "/" + storageStatus + "/" + smtp + "/" + api + "/" + channel + "/" + selectedOk;
        var errors = DiagnosticErrorBuffer.drain();
        boolean retry = "FAILED".equals(lastDelivery);
        boolean report = mailEnabled && (startup || !signature.equals(lastSignature) || !errors.empty() || retry);
        if (!mailEnabled) lastDelivery = "DISABLED";
        if (report) {
            boolean healthy = databaseOk && migrationsOk && !"DOWN".equals(storageStatus) && selectedOk && optionalOk && errors.empty();
            String subject = startup
                    ? (healthy ? "[DESCO PROD] Sistema levantado correctamente" : "[DESCO PROD] Arranque con incidencias")
                    : (healthy ? "[DESCO PROD] Integraciones recuperadas" : "[DESCO PROD] Alerta de integraciones / ejecución");
            var rows = List.of(
                    new DiagnosticMailView.Row("Sistema", "UP", "Arranque completado; aplicación en ejecución"),
                    new DiagnosticMailView.Row("Base de datos", db, dbDetail),
                    new DiagnosticMailView.Row("Migraciones Flyway", migrationStatus, migrationDetail),
                    new DiagnosticMailView.Row("Cloudinary", storageStatus, storageDetail),
                    new DiagnosticMailView.Row("Brevo SMTP", smtp, "Conexión y autenticación SMTP"),
                    new DiagnosticMailView.Row("Brevo API", api, "Canal HTTPS alternativo"),
                    new DiagnosticMailView.Row("Factiliza", factiliza, providerDetail(factiliza, "Consulta DNI verificada", "Registro manual disponible")),
                    new DiagnosticMailView.Row("AbstractAPI", emailValidation, providerDetail(emailValidation,
                            "Pruebas de correo válido e inválido superadas", "Validación externa omitida")));
            String title = subject.substring("[DESCO PROD] ".length());
            String environment = "PROD" + (env.getProperty("app.prod.local-test", Boolean.class, false) ? " · simulación local" : "");
            String incidents = errors.empty() ? "" : errors.summary();
            try {
                String recipient = env.getProperty("app.diagnostics.recipient", "tresdynx@gmail.com");
                if (selectedApi || (!"UP".equals(smtp) && "UP".equals(api))) {
                    var body = DiagnosticMailView.render(title, healthy, Instant.now(), environment, rows, incidents, "API HTTPS");
                    brevo.send(recipient, subject, body.text(), body.html());
                    lastDelivery = "API_ACCEPTED";
                } else if ("UP".equals(smtp)) {
                    var body = DiagnosticMailView.render(title, healthy, Instant.now(), environment, rows, incidents, "SMTP");
                    DiagnosticMailView.send(mail, env.getRequiredProperty("app.brevo.sender-email"),
                            env.getProperty("app.brevo.sender-name", "DESCO"), recipient, subject, body);
                    lastDelivery = "SMTP_ACCEPTED";
                } else throw new IllegalStateException("Sin transporte de diagnóstico disponible.");
                LOG.info("[DIAGNOSTIC] Notificación aceptada: {}", lastDelivery);
            } catch (Exception ex) {
                lastDelivery = "FAILED";
                DiagnosticErrorBuffer.restore(errors);
                LOG.warn("[DIAGNOSTIC] No se pudo enviar notificación ({}); se reintentará en el siguiente ciclo.", ex.getClass().getSimpleName());
            }
        }
        lastSignature = signature;
        boolean deliveryOk = !mailEnabled || (selectedApi ? "API_ACCEPTED".equals(lastDelivery) : "SMTP_ACCEPTED".equals(lastDelivery));
        cached = (databaseOk && migrationsOk && !"DOWN".equals(storageStatus) && selectedOk && deliveryOk ? Health.up() : Health.down())
                .withDetail("database", db).withDetail("migrations", migrationStatus)
                .withDetail("storage", storageStatus).withDetail("brevoSmtp", smtp)
                .withDetail("brevoApi", api).withDetail("selectedMail", channel)
                .withDetail("factiliza", factiliza).withDetail("emailValidation", emailValidation)
                .withDetail("notification", lastDelivery).build();
        LOG.info("[HEALTH] entorno={} storage={} brevo.smtp={} brevo.api={} canalSeleccionado={} estado={} notificacion={}",
                prod ? "PROD" : "DEV", storageStatus, smtp, api, channel, cached.getStatus(), lastDelivery);
    }

    private static String providerDetail(String status, String verified, String fallback) {
        return "UP".equals(status) ? verified : fallback + ("DOWN".equals(status) ? "; hasta el próximo arranque"
                : "RECOVERING".equals(status) ? "; prueba automática de recuperación pendiente" : "");
    }

    private static String storageFailure(Exception ex) {
        // Solo etapas controladas por el adaptador, nunca mensajes arbitrarios del proveedor.
        String message = ex.getMessage();
        if (message != null && message.matches("Cloudinary (UPLOAD|READ|UPDATE|READ_UPDATED|LIST|DELETE/VERIFY) falló \\([A-Za-z0-9_$]+\\)\\."))
            return message;
        return ex.getClass().getSimpleName();
    }

    @Override public Health health() { return cached; }
}
