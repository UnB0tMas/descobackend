package com.franco.desco.adapter.out.http.email;

import com.franco.desco.application.shared.port.out.EmailValidationPort;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.mock.env.MockEnvironment;
import tools.jackson.databind.json.JsonMapper;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

import static org.assertj.core.api.Assertions.assertThat;

class AbstractEmailValidationAdapterTest {
    private static final String VALID_RESPONSE = """
            {
              "deliverability": "DELIVERABLE",
              "is_valid_format": {"value": true},
              "is_mx_found": {"value": true},
              "is_smtp_valid": {"value": true}
            }
            """;

    private final AtomicInteger status = new AtomicInteger(200);
    private final AtomicInteger requests = new AtomicInteger();
    private final AtomicInteger redirects = new AtomicInteger();
    private final AtomicReference<String> query = new AtomicReference<>();
    private final AtomicReference<String> payload = new AtomicReference<>(VALID_RESPONSE);
    private HttpServer server;

    @BeforeEach
    void startServer() throws IOException {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/v1", exchange -> {
            redirects.incrementAndGet();
            exchange.getResponseHeaders().set("Location", "/v1/?" + exchange.getRequestURI().getRawQuery());
            exchange.sendResponseHeaders(301, -1);
            exchange.close();
        });
        server.createContext("/v1/", exchange -> {
            requests.incrementAndGet();
            query.set(exchange.getRequestURI().getRawQuery());
            byte[] body = payload.get().getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().set("Content-Type", "application/json");
            exchange.sendResponseHeaders(status.get(), body.length);
            try (var output = exchange.getResponseBody()) {
                output.write(body);
            }
        });
        server.start();
    }

    @AfterEach
    void stopServer() {
        if (server != null) {
            server.stop(0);
        }
    }

    @Test
    void deliverableWithSmtpValidCanBeCached() {
        AbstractEmailValidationAdapter adapter = adapter("example-key");

        assertThat(adapter.validate("TEST@EXAMPLE.COM")).isEqualTo(EmailValidationPort.Result.VALID);
        assertThat(adapter.validate("test@example.com")).isEqualTo(EmailValidationPort.Result.VALID);
        assertThat(requests.get()).isEqualTo(1);
    }

    @Test
    void undeliverableWithoutReasonIsInconclusive() {
        payload.set("""
                {"deliverability":"UNDELIVERABLE","is_valid_format":{"value":true},
                 "is_mx_found":{"value":true},"is_smtp_valid":{"value":false}}
                """);

        assertThat(adapter("example-key").validate("bad@example.com"))
                .isEqualTo(EmailValidationPort.Result.UNKNOWN);
    }

    @Test
    void repeatedInvalidAddressIsCachedWithoutConsumingAnotherRequest() {
        payload.set("""
                {"email_deliverability":{"status":"undeliverable","is_format_valid":true,"is_mx_valid":false}}
                """);
        var adapter = adapter("example-key");
        assertThat(adapter.validate("BAD@example.invalid")).isEqualTo(EmailValidationPort.Result.INVALID);
        assertThat(adapter.validate("bad@example.invalid")).isEqualTo(EmailValidationPort.Result.INVALID);
        assertThat(requests.get()).isEqualTo(1);
    }

    @Test
    void unknownDoesNotPass() {
        payload.set("""
                {"deliverability":"UNKNOWN","is_valid_format":{"value":true},
                 "is_mx_found":{"value":true},"is_smtp_valid":{"value":null}}
                """);

        assertThat(adapter("example-key").validate("maybe@example.com"))
                .isEqualTo(EmailValidationPort.Result.UNKNOWN);
    }

    @Test
    void smtpFailureWithUnknownDeliverabilityIsNotInvalid() {
        payload.set("""
                {"deliverability":"UNKNOWN","is_valid_format":{"value":true},
                 "is_mx_found":{"value":true},"is_smtp_valid":{"value":false}}
                """);
        assertThat(adapter("example-key").validate("test@example.com"))
                .isEqualTo(EmailValidationPort.Result.UNKNOWN);
    }

    @Test
    void riskyWithSmtpFailureIsNotInvalid() {
        payload.set("""
                {"deliverability":"RISKY","is_valid_format":{"value":true},
                 "is_mx_found":{"value":true},"is_smtp_valid":{"value":false}}
                """);
        assertThat(adapter("example-key").validate("test@example.com"))
                .isEqualTo(EmailValidationPort.Result.UNKNOWN);
    }

    @Test
    void explicitInvalidFormatStillFails() {
        payload.set("""
                {"deliverability":"UNKNOWN","is_valid_format":{"value":false}}
                """);
        assertThat(adapter("example-key").validate("bad@example.com"))
                .isEqualTo(EmailValidationPort.Result.INVALID);
    }

    @Test
    void unexpectedResponseDoesNotPass() {
        payload.set("{\"deliverability\":123}");

        assertThat(adapter("example-key").validate("maybe@example.com"))
                .isEqualTo(EmailValidationPort.Result.UNAVAILABLE);
    }

    @Test
    void httpErrorsDoNotPassOrCache() {
        status.set(429);
        AbstractEmailValidationAdapter adapter = adapter("example-key");

        assertThat(adapter.validate("test@example.com")).isEqualTo(EmailValidationPort.Result.UNAVAILABLE);
        assertThat(adapter.retryAfterMillis()).isPositive();
        assertThat(adapter.validate("test@example.com")).isEqualTo(EmailValidationPort.Result.UNAVAILABLE);
        assertThat(requests.get()).isEqualTo(1);
        status.set(500);
        assertThat(adapter("example-key").validate("test@example.com")).isEqualTo(EmailValidationPort.Result.UNAVAILABLE);
        assertThat(requests.get()).isEqualTo(2);
    }

    @Test
    void missingApiKeyDoesNotConsumeRequests() {
        assertThat(adapter("").validate("test@example.com")).isEqualTo(EmailValidationPort.Result.UNAVAILABLE);
        assertThat(requests.get()).isZero();
    }

    @Test
    void intelligenceDeliverableIsRecognized() {
        payload.set("""
                {"email_deliverability":{"status":"deliverable","status_detail":"valid_email",
                  "is_format_valid":true,"is_mx_valid":true,"is_smtp_valid":true}}
                """);
        var adapter = adapter("example-key");
        assertThat(adapter.validate("test@example.com")).isEqualTo(EmailValidationPort.Result.VALID);
        assertThat(adapter.validate("test@example.com")).isEqualTo(EmailValidationPort.Result.VALID);
        assertThat(requests.get()).isEqualTo(1);
    }

    @Test
    void intelligenceUndeliverableIsRecognized() {
        payload.set("""
                {"email_deliverability":{"status":"undeliverable","is_format_valid":true,
                  "is_mx_valid":false,"is_smtp_valid":false}}
                """);
        assertThat(adapter("example-key").validate("test@example.invalid"))
                .isEqualTo(EmailValidationPort.Result.INVALID);
    }

    @Test
    void intelligenceUnknownIsNotDeclaredInvalid() {
        payload.set("""
                {"email_deliverability":{"status":"unknown","is_format_valid":true,
                  "is_mx_valid":true,"is_smtp_valid":false}}
                """);
        assertThat(adapter("example-key").validate("test@example.com"))
                .isEqualTo(EmailValidationPort.Result.UNKNOWN);
    }

    @Test
    void endpointWithoutTrailingSlashUsesCanonicalPathAndPreservesQuery() {
        var env = new MockEnvironment()
                .withProperty("app.email-validation.api-key", "example-key")
                .withProperty("app.email-validation.url",
                        "http://127.0.0.1:" + server.getAddress().getPort() + "/v1");
        var adapter = new AbstractEmailValidationAdapter(new JsonMapper(), env);
        assertThat(adapter.validate("test+alias@example.com"))
                .isEqualTo(EmailValidationPort.Result.VALID);
        assertThat(redirects.get()).isZero();
        assertThat(requests.get()).isEqualTo(1);
        assertThat(query.get()).isEqualTo("api_key=example-key&email=test%2Balias%40example.com");
    }

    @Test
    void unexpectedRedirectIsNotFollowedOrDeclaredInvalid() {
        server.createContext("/redirect/", exchange -> {
            exchange.getResponseHeaders().set("Location", "/v1/");
            exchange.sendResponseHeaders(301, -1);
            exchange.close();
        });
        var env = new MockEnvironment()
                .withProperty("app.email-validation.api-key", "example-key")
                .withProperty("app.email-validation.url",
                        "http://127.0.0.1:" + server.getAddress().getPort() + "/redirect/");
        assertThat(new AbstractEmailValidationAdapter(new JsonMapper(), env).validate("test@example.com"))
                .isEqualTo(EmailValidationPort.Result.UNAVAILABLE);
        assertThat(requests.get()).isZero();
    }

    @Test
    void intelligenceMailboxExplicitlyRejectedButFullMailboxIsInconclusive() {
        payload.set("""
                {"email_deliverability":{"status":"undeliverable","status_detail":"invalid_mailbox",
                  "is_format_valid":true,"is_mx_valid":true,"is_smtp_valid":false}}
                """);
        assertThat(adapter("example-key").validate("bad@example.com"))
                .isEqualTo(EmailValidationPort.Result.INVALID);
        payload.set(payload.get().replace("invalid_mailbox", "full_mailbox"));
        assertThat(adapter("example-key").validate("real@example.com"))
                .isEqualTo(EmailValidationPort.Result.UNKNOWN);
    }

    @Test
    void recoveryProbeBypassesCacheAndRespectsCompletionInterval() {
        var adapter = adapter("example-key");
        assertThat(adapter.validate("test@example.com")).isEqualTo(EmailValidationPort.Result.VALID);
        long completed = System.nanoTime();
        assertThat(adapter.probe("test@example.com")).isEqualTo(EmailValidationPort.Result.VALID);
        assertThat(java.util.concurrent.TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - completed))
                .isGreaterThanOrEqualTo(1900L);
        assertThat(requests.get()).isEqualTo(2);
    }

    @Test
    void retryAfterSupportsSecondsAndHttpDate() {
        assertThat(AbstractEmailValidationAdapter.retryDelayMillis("120")).isEqualTo(120_000L);
        assertThat(AbstractEmailValidationAdapter.retryDelayMillis("")).isEqualTo(60_000L);
        String future = java.time.ZonedDateTime.now(java.time.ZoneOffset.UTC).plusMinutes(3)
                .format(java.time.format.DateTimeFormatter.RFC_1123_DATE_TIME);
        assertThat(AbstractEmailValidationAdapter.retryDelayMillis(future)).isGreaterThan(170_000L);
    }

    private AbstractEmailValidationAdapter adapter(String apiKey) {
        MockEnvironment environment = new MockEnvironment()
                .withProperty("app.email-validation.api-key", apiKey)
                .withProperty("app.email-validation.url",
                        "http://127.0.0.1:" + server.getAddress().getPort() + "/v1/");
        return new AbstractEmailValidationAdapter(new JsonMapper(), environment);
    }
}
