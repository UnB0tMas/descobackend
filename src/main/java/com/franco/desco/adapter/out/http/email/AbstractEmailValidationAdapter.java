package com.franco.desco.adapter.out.http.email;

import com.franco.desco.application.shared.port.out.EmailValidationPort;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.core.env.Environment;
import org.springframework.stereotype.Component;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.time.ZonedDateTime;
import java.time.format.DateTimeFormatter;
import java.util.Locale;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.TimeUnit;

/** Adaptador HTTP. El API key y los correos nunca se imprimen en logs. */
@Component
public final class AbstractEmailValidationAdapter implements EmailValidationPort {
    private static final Logger log = LoggerFactory.getLogger(AbstractEmailValidationAdapter.class);
    private static final String PROVIDER = "AbstractEmailValidation";
    private static final long CACHE_NANOS = TimeUnit.MINUTES.toNanos(10);
    private static final int MAX_CACHE = 500;

    private final JsonMapper mapper;
    private final HttpClient client;
    private final String endpoint;
    private final String apiKey;
    private final Duration readTimeout;
    private record CachedResult(Result result, long expiresAt) {}
    private final ConcurrentHashMap<String, CachedResult> resultCache = new ConcurrentHashMap<>();
    private long lastRequestCompleted;
    private boolean requestCompleted;
    private volatile long retryUntilNanos;
    private static final long MIN_REQUEST_INTERVAL_NANOS = TimeUnit.SECONDS.toNanos(2);

    public AbstractEmailValidationAdapter(JsonMapper mapper, Environment env) {
        this.mapper = mapper;
        this.apiKey = env.getProperty("app.email-validation.api-key", "").trim();
        this.endpoint = canonicalEndpoint(env.getProperty("app.email-validation.url", "https://emailreputation.abstractapi.com/v1/"));
        this.readTimeout = Duration.ofMillis(timeout(env, "app.email-validation.read-timeout-ms", 5000));
        this.client = HttpClient.newBuilder()
                .connectTimeout(Duration.ofMillis(timeout(env, "app.email-validation.connect-timeout-ms", 3000)))
                .followRedirects(HttpClient.Redirect.NEVER)
                .build();
    }

    @Override
    public synchronized Result validate(String email) {
        return validateInternal(email, false);
    }

    @Override
    public synchronized Result probe(String email) {
        // Una recuperación no puede aprobarse con datos antiguos.
        resultCache.clear();
        return validateInternal(email, true);
    }

    @Override
    public long retryAfterMillis() {
        long deadline = retryUntilNanos;
        if (deadline == 0) return 0L;
        long remaining = deadline - System.nanoTime();
        return remaining > 0 ? TimeUnit.NANOSECONDS.toMillis(remaining) + 1 : 0L;
    }

    private Result validateInternal(String email, boolean fresh) {
        if (email == null || email.isBlank()) return Result.INVALID;
        String normalized = email.trim().toLowerCase(Locale.ROOT);
        long start = System.nanoTime();
        if (retryAfterMillis() > 0) return Result.UNAVAILABLE;
        CachedResult cached = fresh ? null : resultCache.get(normalized);
        if (cached != null && System.nanoTime() - cached.expiresAt() < 0) {
            log.info(">> API CACHE proveedor={} resultado={} duracionMs=0", PROVIDER, cached.result());
            return cached.result();
        }
        if (cached != null) resultCache.remove(normalized);
        if (apiKey.isBlank()) {
            log.error(">> API ERROR TECNICO proveedor={} http=0 motivo=API_KEY_NO_CONFIGURADA duracionMs={}",
                    PROVIDER, elapsed(start));
            return Result.UNAVAILABLE;
        }
        try {
            URI uri = URI.create(endpoint + (endpoint.contains("?") ? "&" : "?")
                    + "api_key=" + URLEncoder.encode(apiKey, StandardCharsets.UTF_8)
                    + "&email=" + URLEncoder.encode(normalized, StandardCharsets.UTF_8));
            HttpRequest request = HttpRequest.newBuilder(uri)
                    .timeout(readTimeout)
                    .header("Accept", "application/json")
                    .GET()
                    .build();

            // Pausa desde la finalización, no desde el inicio de la consulta anterior.
            if (requestCompleted) {
                long remaining = MIN_REQUEST_INTERVAL_NANOS - (System.nanoTime() - lastRequestCompleted);
                if (remaining > 0) TimeUnit.NANOSECONDS.sleep(remaining);
            }
            log.info(">> API INICIO proveedor={} metodo=GET duracionMs=0", PROVIDER);
            HttpResponse<String> response;
            try {
                response = client.send(request, HttpResponse.BodyHandlers.ofString());
            } finally {
                lastRequestCompleted = System.nanoTime();
                requestCompleted = true;
            }
            int http = response.statusCode();
            if (http != 200) {
                if (http == 429 || http == 503) {
                    long delay = retryDelayMillis(response.headers().firstValue("Retry-After").orElse(""));
                    retryUntilNanos = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(delay);
                    log.warn(">> API ERROR HTTP proveedor={} http={} retryAfterMs={} duracionMs={}",
                            PROVIDER, http, delay, elapsed(start));
                } else {
                    log.warn(">> API ERROR HTTP proveedor={} http={} duracionMs={}", PROVIDER, http, elapsed(start));
                }
                return Result.UNAVAILABLE;
            }

            JsonNode body = mapper.readTree(response.body());
            // Email Intelligence usa email_deliverability; conservar el contrato legado.
            JsonNode delivery = body.path("email_deliverability");
            boolean intelligence = delivery.isObject();
            String deliverability = intelligence ? delivery.path("status").stringValue("")
                    : body.path("deliverability").stringValue("");
            Boolean format = flag(intelligence ? delivery.path("is_format_valid") : body.path("is_valid_format"));
            Boolean mx = flag(intelligence ? delivery.path("is_mx_valid") : body.path("is_mx_found"));
            Boolean smtp = flag(intelligence ? delivery.path("is_smtp_valid") : body.path("is_smtp_valid"));
            String detail = intelligence ? delivery.path("status_detail").stringValue("") : "";
            boolean recognized = deliverability.matches("(?i)DELIVERABLE|UNDELIVERABLE|UNKNOWN|RISKY");
            log.info(">> API RESPUESTA proveedor={} http={} contrato={} estado={} detalle={} formato={} mx={} smtp={} duracionMs={}",
                    PROVIDER, http, intelligence ? "INTELLIGENCE" : "LEGACY",
                    recognized ? deliverability.toUpperCase(Locale.ROOT) : "NO_RECONOCIDO",
                    detail.matches("[a-zA-Z_]{1,64}") ? detail : "NO_INFORMADO",
                    format, mx, smtp, elapsed(start));
            // Un contrato desconocido es un fallo técnico, no un correo inválido.
            if (!recognized || format == null) return Result.UNAVAILABLE;
            // Rechazar solo evidencia concreta; SMTP negativo o UNDELIVERABLE aislados no bastan.
            boolean explicitMailbox = intelligence && "invalid_mailbox".equalsIgnoreCase(detail)
                    && Boolean.TRUE.equals(format) && Boolean.TRUE.equals(mx) && Boolean.FALSE.equals(smtp);
            if (Boolean.FALSE.equals(format) || ("UNDELIVERABLE".equalsIgnoreCase(deliverability)
                    && (Boolean.FALSE.equals(mx) || explicitMailbox))) {
                log.info(">> API ERROR FUNCIONAL proveedor={} http={} resultado=INVALID duracionMs={}",
                        PROVIDER, http, elapsed(start));
                return cache(normalized, Result.INVALID);
            }
            if ("DELIVERABLE".equalsIgnoreCase(deliverability)
                    && Boolean.TRUE.equals(format)
                    && Boolean.TRUE.equals(mx)
                    && Boolean.TRUE.equals(smtp)) {
                log.info(">> API EXITOSO proveedor={} http={} resultado=VALID duracionMs={}",
                        PROVIDER, http, elapsed(start));
                return cache(normalized, Result.VALID);
            }
            log.warn(">> API VERIFICACION INCONCLUSA proveedor={} http={} formato={} mx={} smtp={} duracionMs={}",
                    PROVIDER, http, format, mx, smtp, elapsed(start));
            return Result.UNKNOWN;
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            log.error(">> API ERROR TECNICO proveedor={} http=0 causa={} duracionMs={}",
                    PROVIDER, ex.getClass().getSimpleName(), elapsed(start));
            return Result.UNAVAILABLE;
        } catch (Exception ex) {
            // No registrar el mensaje de error: puede incluir la URL con la API key.
            log.error(">> API ERROR TECNICO proveedor={} http=0 causa={} duracionMs={}",
                    PROVIDER, ex.getClass().getSimpleName(), elapsed(start));
            return Result.UNAVAILABLE;
        }
    }

    // Retry-After admite segundos o fecha HTTP; el valor predeterminado evita ráfagas.
    static long retryDelayMillis(String raw) {
        final long fallback = 60_000L;
        final long cap = TimeUnit.DAYS.toMillis(30);
        try {
            String value = raw.trim();
            long millis;
            if (value.matches("[0-9]+")) {
                long seconds = Long.parseLong(value);
                millis = seconds >= cap / 1000 ? cap : seconds * 1000;
            } else {
                millis = Duration.between(Instant.now(),
                        ZonedDateTime.parse(value, DateTimeFormatter.RFC_1123_DATE_TIME).toInstant()).toMillis();
            }
            return Math.max(fallback, Math.min(cap, millis));
        } catch (RuntimeException ex) {
            // Un número desbordado representa una espera larga, no autorización para reintentar.
            return raw != null && raw.trim().matches("[0-9]+") ? cap : fallback;
        }
    }

    private Result cache(String email, Result result) {
        if (resultCache.size() >= MAX_CACHE) resultCache.clear();
        resultCache.put(email, new CachedResult(result, System.nanoTime() + CACHE_NANOS));
        return result;
    }

    // El recurso de Abstract es /v1/. Evita el 301 de /v1 sin reenviar credenciales.
    private static String canonicalEndpoint(String value) {
        String endpoint = value.trim();
        return endpoint.endsWith("/v1") ? endpoint + "/" : endpoint;
    }

    private static Boolean flag(JsonNode node) {
        JsonNode value = node.isObject() ? node.path("value") : node;
        return value.isBoolean() ? value.asBoolean() : null;
    }

    private static long timeout(Environment env, String property, long fallback) {
        try {
            long value = Long.parseLong(env.getProperty(property, Long.toString(fallback)));
            return value > 0 && value <= 30000 ? value : fallback;
        } catch (NumberFormatException ex) {
            return fallback;
        }
    }

    private static long elapsed(long started) {
        return TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started);
    }
}
