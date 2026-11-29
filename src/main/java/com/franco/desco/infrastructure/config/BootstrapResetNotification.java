package com.franco.desco.infrastructure.config;

import com.franco.desco.adapter.out.mail.BrevoHttpClient;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.core.annotation.Order;
import org.springframework.core.env.Environment;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.time.Instant;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.List;
import java.util.Locale;

@Component
@Order(6)
public final class BootstrapResetNotification implements ApplicationRunner {
    private static final Logger LOG = LoggerFactory.getLogger(BootstrapResetNotification.class);
    private static final String RESET_PREFIX = "DESCO_RESET_CUENTAS_";
    private static final String MAIL_PREFIX = "DESCO_RESET_MAIL_";
    private static final List<String> USERS = List.of("admin", "supervisor_ventas", "supervisor_tecnica", "supervisor_almacen");
    private static final List<String> DOCUMENTS = List.of("DESCO-ADMIN", "DESCO-SUP-VENTAS", "DESCO-SUP-TECNICA", "DESCO-SUP-ALMACEN");
    private static final DateTimeFormatter DATE = DateTimeFormatter.ofPattern("dd/MM/yyyy · HH:mm:ss", Locale.forLanguageTag("es-PE"))
            .withZone(ZoneId.of("America/Lima"));

    private final Environment env;
    private final JdbcTemplate jdbc;
    private final TransactionTemplate tx;
    private final JavaMailSender mail;
    private final BrevoHttpClient brevo;
    private final PasswordEncoder encoder;
    private volatile boolean started;
    private volatile boolean completed;

    public BootstrapResetNotification(Environment env, JdbcTemplate jdbc, PlatformTransactionManager manager,
                                      JavaMailSender mail, BrevoHttpClient brevo, PasswordEncoder encoder) {
        this.env = env;
        this.jdbc = jdbc;
        this.tx = new TransactionTemplate(manager);
        this.mail = mail;
        this.brevo = brevo;
        this.encoder = encoder;
    }

    @Override
    public void run(ApplicationArguments args) {
        started = true;
        notifyPending();
    }

    @Scheduled(initialDelay = 900000, fixedDelay = 900000)
    public void retry() {
        if (started && !completed) notifyPending();
    }

    private synchronized void notifyPending() {
        if (completed || !env.getProperty("app.bootstrap.reset-mail.enabled", Boolean.class, true)) return;
        if (!env.getProperty("app.bootstrap.reset-passwords", Boolean.class, false)) return;
        if (brevo.disabledInProduction()) return;
        String id = env.getProperty("app.bootstrap.reset-id", "").trim().toUpperCase(Locale.ROOT);
        if (!id.matches("[A-Z0-9_-]{1,48}")) return;
        try {
            Boolean done = tx.execute(status -> deliver(id));
            completed = Boolean.TRUE.equals(done);
        } catch (Exception ex) {
            // No registrar credenciales ni contenido del mensaje.
            LOG.warn("[BOOTSTRAP MAIL] Notificación {} pendiente ({}); se reintentará.", id, ex.getClass().getSimpleName());
        }
    }

    private boolean deliver(String id) {
        String resetKey = RESET_PREFIX + id;
        String mailKey = MAIL_PREFIX + id;
        // Una lectura de tabla inicia la transacción JDBC antes del applock.
        if (!exists(resetKey)) return false;
        Integer lock = jdbc.queryForObject("""
                DECLARE @descoNoCount BIT = CASE WHEN (@@OPTIONS & 512) = 512 THEN 1 ELSE 0 END;
                SET NOCOUNT ON;
                DECLARE @r INT;
                EXEC @r=sys.sp_getapplock @Resource=?, @LockMode='Exclusive',
                    @LockOwner='Transaction', @LockTimeout=15000, @DbPrincipal='public';
                IF @descoNoCount = 0 SET NOCOUNT OFF;
                SELECT @r;
                """, Integer.class, mailKey);
        if (lock == null || lock < 0) throw new IllegalStateException("No se pudo reservar el envío.");
        if (!exists(resetKey)) return false;
        if (exists(mailKey)) return true;

        String recipient = env.getProperty("app.bootstrap.reset-mail.recipient", "tresdynx@gmail.com").trim();
        if (!recipient.matches("[^@\\s]+@[^@\\s]+\\.[^@\\s]+")) throw new IllegalStateException("Destinatario inválido.");
        String environment = SmtpMode.isProductionProfile(env) ? "PROD" : "DEV";
        if ("PROD".equals(environment) && env.getProperty("app.prod.local-test", Boolean.class, false)) environment = "PROD LOCAL";
        String password = currentTemporaryPassword();
        boolean adminRequiresChange = env.getProperty("app.bootstrap.reset-admin-requires-change", Boolean.class, true);
        var body = render(id, environment, password, Instant.now(), adminRequiresChange);
        String subject = "[DESCO " + environment + "] Restablecimiento de cuentas";
        try {
            if (brevo.active()) {
                brevo.send(recipient, subject, body.text(), body.html());
            } else {
                // Notificación explícita de recuperación, independiente del OTP local de DEV.
                DiagnosticMailView.send(mail, env.getRequiredProperty("app.brevo.sender-email"),
                        env.getProperty("app.brevo.sender-name", "DESCO"), recipient, subject, body);
            }
        } catch (Exception ex) {
            throw new IllegalStateException("No se pudo enviar la notificación de recuperación.", ex);
        }
        Integer affected = jdbc.queryForObject("""
                DECLARE @descoNoCount BIT = CASE WHEN (@@OPTIONS & 512) = 512 THEN 1 ELSE 0 END;
                SET NOCOUNT ON;
                INSERT config.CargaInicial(codigo) VALUES (?);
                DECLARE @descoAffected INT = @@ROWCOUNT;
                IF @descoNoCount = 0 SET NOCOUNT OFF;
                SELECT @descoAffected;
                """, Integer.class, mailKey);
        if (!Integer.valueOf(1).equals(affected)) {
            throw new IllegalStateException("No se pudo registrar el envío. Filas afectadas: " + affected);
        }
        LOG.info("[BOOTSTRAP MAIL] Notificación {} aceptada por el transporte de correo.", id);
        return true;
    }

    private boolean exists(String key) {
        return Integer.valueOf(1).equals(jdbc.queryForObject(
                "SELECT COUNT(1) FROM config.CargaInicial WHERE codigo=?", Integer.class, key));
    }

    private String currentTemporaryPassword() {
        if (!env.getProperty("app.bootstrap.reset-mail.include-password", Boolean.class, false)) return null;
        String password = env.getProperty("app.bootstrap.reset-password", "");
        if (password.isBlank()) return null;
        for (int i = 0; i < USERS.size(); i++) {
            List<String> hashes = jdbc.query("""
                    SELECT U.password_hash FROM seg.Usuario U
                    JOIN org.Persona P ON P.persona_id=U.persona_id
                    WHERE U.nombre_usuario=? AND P.tipo_documento='OTRO' AND P.numero_documento=?
                      AND U.estado=1 AND U.estado_cuenta='ACTIVA'
                    """, (rs, n) -> rs.getString(1), USERS.get(i), DOCUMENTS.get(i));
            if (hashes.size() != 1 || !encoder.matches(password, hashes.getFirst())) return null;
        }
        return password;
    }

    static DiagnosticMailView.Content render(String id, String environment, String password, Instant date, boolean adminRequiresChange) {
        String time = DATE.format(date) + " (Perú)";
        StringBuilder text = new StringBuilder("Restablecimiento de cuentas confirmado\n")
                .append(time).append(" | ").append(environment).append("\nOperación: ").append(id).append("\n\n");
        StringBuilder rows = new StringBuilder();
        for (String user : USERS) {
            text.append(user).append(" — Restablecida\n");
            rows.append("<tr><td style=\"padding:12px 0;border-bottom:1px solid #e3e8ed;font-size:14px;font-weight:600;color:#344054;\">")
                    .append(escape(user)).append("</td><td align=\"right\" style=\"padding:12px 0;border-bottom:1px solid #e3e8ed;\"><span style=\"background:#ecfdf3;color:#067647;border-radius:6px;padding:5px 9px;font-size:11px;font-weight:700;\">RESTABLECIDA</span></td></tr>");
        }
        String message = password == null ? "La clave base no se incluye: envío desactivado o alguna cuenta ya cambió su contraseña."
                : "Contraseña base: " + password;
        String policy = adminRequiresChange
                ? "Cambio de contraseña obligatorio al ingresar. El doble factor se conserva."
                : "Administrador: cambio opcional. Supervisores: cambio obligatorio al ingresar. El doble factor se conserva.";
        text.append("\n").append(message).append("\n").append(policy);
        String html = """
                <!doctype html><html lang="es"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
                <body style="margin:0;padding:0;background:#f2f4f7;color:#101828;font-family:'Segoe UI',Arial,sans-serif;">
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0"><tr><td align="center" style="padding:32px 12px;">
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width:540px;">
                <tr><td align="center" style="padding:0 0 16px;font-size:14px;font-weight:700;color:#1a3a5c;">DESCO</td></tr>
                <tr><td style="background:#ffffff;border:1px solid #e3e8ed;border-radius:14px;overflow:hidden;">
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0">
                <tr><td style="background:#1a3a5c;padding:22px 26px;color:#ffffff;"><div style="font-size:12px;color:#dbe7f3;letter-spacing:.5px;">UOT SARA SARA</div><div style="font-size:22px;font-weight:700;margin-top:5px;">Seguridad de cuentas</div></td></tr>
                <tr><td style="padding:22px 26px;"><div style="font-size:12px;color:#475467;">%s &nbsp;·&nbsp; %s</div>
                <div style="margin:14px 0 8px;padding:13px 15px;border-radius:8px;background:#edf4fb;color:#1a3a5c;font-size:16px;font-weight:700;">Restablecimiento confirmado</div>
                <div style="font-size:12px;color:#667085;margin-bottom:12px;">Operación: %s</div>
                <table role="presentation" width="100%%" cellspacing="0" cellpadding="0">%s</table>
                <div style="margin-top:18px;padding:13px 15px;border-radius:8px;background:#f8fafc;color:#344054;font-size:13px;line-height:1.6;word-break:break-word;">%s</div>
                <div style="margin-top:12px;font-size:12px;line-height:1.6;color:#475467;">%s</div>
                </td></tr><tr><td align="center" style="background:#f8fafc;border-top:1px solid #e3e8ed;padding:13px;color:#667085;font-size:11px;">DESCO · Notificación de seguridad</td></tr>
                </table></td></tr></table></td></tr></table></body></html>
                """;
        // Sustitución explícita de marcadores: los porcentajes de HTML no son formatos.
        html = html.replace("width=\"100%%\"", "width=\"100%\"");
        String[] values = {escape(time), escape(environment), escape(id), rows.toString(), escape(message), escape(policy)};
        StringBuilder result = new StringBuilder();
        int start = 0;
        for (String value : values) {
            int pos = html.indexOf("%s", start);
            result.append(html, start, pos).append(value);
            start = pos + 2;
        }
        result.append(html.substring(start));
        return new DiagnosticMailView.Content(text.toString(), result.toString());
    }

    private static String escape(String value) {
        return value.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
                .replace("\"", "&quot;").replace("'", "&#39;");
    }
}
