package com.franco.desco.infrastructure.config;

import jakarta.mail.MessagingException;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.mail.javamail.MimeMessageHelper;
import java.io.UnsupportedEncodingException;
import java.time.Instant;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.List;
import java.util.Locale;

/** Vista de diagnóstico sin datos de negocio, con alternativa de texto para clientes de correo. */
final class DiagnosticMailView {
    private static final DateTimeFormatter DATE = DateTimeFormatter.ofPattern("dd/MM/yyyy · HH:mm:ss", Locale.forLanguageTag("es-PE"))
            .withZone(ZoneId.of("America/Lima"));
    record Row(String label, String status, String detail) {}
    record Content(String text, String html) {}

    static Content render(String title, boolean healthy, Instant date, String environment,
                          List<Row> rows, String errors, String transport) {
        String time = DATE.format(date) + " (Perú)";
        StringBuilder plain = new StringBuilder(title).append("\n").append(time)
                .append(" | ").append(environment).append("\n\n");
        StringBuilder html = new StringBuilder("""
                <!doctype html><html lang="es"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1"></head>
                <body style="margin:0;padding:0;background:#f2f4f7;color:#101828;font-family:'Segoe UI',Arial,Helvetica,sans-serif;">
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="background:#f2f4f7;"><tr><td align="center" style="padding:32px 12px;">
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width:540px;">
                <tr><td align="center" style="padding:0 0 16px;font-size:14px;font-weight:700;color:#1a3a5c;">DESCO</td></tr>
                <tr><td style="background:#ffffff;border:1px solid #e3e8ed;border-radius:14px;overflow:hidden;">
                <table role="presentation" width="100%" cellspacing="0" cellpadding="0">
                <tr><td style="background:#1a3a5c;padding:22px 26px;color:#ffffff;">
                <div style="font-size:12px;color:#dbe7f3;letter-spacing:.5px;">UOT SARA SARA</div>
                <div style="font-size:22px;font-weight:700;margin-top:5px;">Diagnóstico del sistema</div>
                </td></tr><tr><td style="padding:22px 26px 12px;">
                """);
        html.append("<div style=\"font-size:12px;color:#475467;\">").append(escape(time)).append(" &nbsp;·&nbsp; ")
                .append(escape(environment)).append("</div><div style=\"margin:14px 0 18px;padding:13px 15px;border-radius:8px;font-size:16px;font-weight:700;background:")
                .append(healthy ? "#edf4fb;color:#1a3a5c" : "#fef3f2;color:#b42318")
                .append(";\">").append(escape(title)).append("</div><table role=\"presentation\" width=\"100%\" cellpadding=\"0\" cellspacing=\"0\">");
        StringBuilder issues = new StringBuilder();
        for (Row row : rows) {
            plain.append(row.label()).append(": ").append(row.status()).append('\n');
            boolean up = "UP".equals(row.status());
            boolean off = "DISABLED".equals(row.status()) || "NOT_TESTED".equals(row.status());
            String statusColor = up ? "#067647" : off ? "#667085" : "#b42318";
            String statusBg = up ? "#ecfdf3" : off ? "#f2f4f7" : "#fef3f2";
            html.append("<tr><td style=\"padding:13px 0;border-bottom:1px solid #e3e8ed;font-size:14px;font-weight:600;color:#344054;\">")
                    .append(escape(row.label())).append("</td><td align=\"right\" style=\"padding:13px 0;border-bottom:1px solid #e3e8ed;\"><span style=\"display:inline-block;white-space:nowrap;padding:5px 10px;border-radius:6px;font-size:11px;font-weight:700;background:")
                    .append(statusBg).append(";color:").append(statusColor).append(";\">").append(escape(row.status())).append("</span></td></tr>");
            if (!up && !off && row.detail() != null && !row.detail().isBlank()) {
                issues.append(row.label()).append(": ").append(row.detail()).append('\n');
            }
        }
        if (errors != null && !errors.isBlank()) issues.append(errors);
        String detail = issues.toString().strip();
        plain.append("\nIncidencias: ").append(detail.isBlank() ? "Ninguna" : "\n" + detail)
                .append("\nCanal: ").append(transport);
        html.append("</table><div style=\"margin-top:18px;font-size:13px;font-weight:700;color:#1a3a5c;\">Incidencias</div><div style=\"margin-top:8px;padding:11px 13px;border-radius:7px;font-size:12px;line-height:1.6;word-break:break-word;background:")
                .append(detail.isBlank() ? "#f8fafc;color:#475467" : "#fef3f2;color:#b42318")
                .append(";\">").append(detail.isBlank() ? "Ninguna" : escape(detail).replace("\n", "<br>"))
                .append("</div></td></tr><tr><td align=\"center\" style=\"background:#f8fafc;border-top:1px solid #e3e8ed;padding:13px 26px;font-size:11px;color:#667085;\">Canal: ")
                .append(escape(transport)).append("</td></tr></table></td></tr></table></td></tr></table></body></html>");
        return new Content(plain.toString(), html.toString());
    }

    static void send(JavaMailSender mail, String from, String name, String to, String subject, Content body)
            throws MessagingException, UnsupportedEncodingException {
        var message = mail.createMimeMessage();
        var helper = new MimeMessageHelper(message, true, "UTF-8");
        helper.setFrom(from, name);
        helper.setTo(to);
        helper.setSubject(subject);
        helper.setText(body.text(), body.html());
        mail.send(message);
    }

    private static String escape(String s) {
        return s == null ? "" : s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
                .replace("\"", "&quot;").replace("'", "&#39;");
    }
}
