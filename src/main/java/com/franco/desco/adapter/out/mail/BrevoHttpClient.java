package com.franco.desco.adapter.out.mail;

import com.franco.desco.infrastructure.config.MailProperties;
import com.franco.desco.infrastructure.config.SmtpMode;
import org.springframework.core.env.Environment;
import org.springframework.stereotype.Component;
import tools.jackson.databind.json.JsonMapper;
import java.net.URI;
import java.net.http.*;
import java.time.Duration;
import java.util.*;

@Component
public class BrevoHttpClient {
    private final Environment env;
    private final MailProperties props;
    private final JsonMapper json;
    private final HttpClient http=HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build();
    public BrevoHttpClient(Environment env, MailProperties props, JsonMapper json) {
        this.env=env; this.props=props; this.json=json;
    }
    public boolean disabledInProduction() {
        return SmtpMode.isProductionProfile(env) && !env.getProperty("app.brevo.enabled", Boolean.class, false);
    }
    public boolean active() {
        return SmtpMode.isProductionProfile(env) && !disabledInProduction() && "api".equalsIgnoreCase(env.getProperty("app.brevo.transport","smtp"));
    }
    private HttpRequest.Builder request(String path) {
        String key=env.getProperty("app.brevo.api-key", "");
        if (key.isBlank()) throw new IllegalStateException("Falta la clave API de Brevo.");
        return HttpRequest.newBuilder(URI.create("https://api.brevo.com/v3"+path))
                .timeout(Duration.ofSeconds(12)).header("api-key",key).header("Accept","application/json");
    }
    public int probe() throws Exception {
        return http.send(request("/smtp/emails?limit=1").GET().build(),HttpResponse.BodyHandlers.discarding()).statusCode();
    }
    public String send(String to,String subject,String text,String html) {
        if (disabledInProduction()) throw new IllegalStateException("Canal Brevo deshabilitado.");
        if (to==null || to.isBlank() || props.from()==null || props.from().isBlank())
            throw new IllegalStateException("Falta remitente verificado o destinatario.");
        try {
            Map<String,Object> data=new LinkedHashMap<>();
            data.put("sender",Map.of("email",props.from(),"name",Objects.toString(props.fromName(),"DESCO")));
            data.put("to",List.of(Map.of("email",to.trim())));
            data.put("subject",subject);
            if (text!=null && !text.isBlank()) data.put("textContent",text);
            if (html!=null && !html.isBlank()) data.put("htmlContent",html);
            if (props.replyTo()!=null && !props.replyTo().isBlank()) data.put("replyTo",Map.of("email",props.replyTo()));
            var resp=http.send(request("/smtp/email").header("Content-Type","application/json")
                    .POST(HttpRequest.BodyPublishers.ofString(json.writeValueAsString(data))).build(),HttpResponse.BodyHandlers.ofString());
            if (resp.statusCode()!=201) throw new IllegalStateException("Brevo HTTP "+resp.statusCode());
            String id=json.readTree(resp.body()).path("messageId").asString();
            if (id.isBlank()) throw new IllegalStateException("Brevo no devolvió identificador de envío.");
            return id;
        } catch (InterruptedException ex) { Thread.currentThread().interrupt(); throw new IllegalStateException("Envío Brevo interrumpido."); }
        catch (Exception ex) { throw new IllegalStateException("No se pudo enviar mediante Brevo API."); }
    }
}
