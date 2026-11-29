package com.franco.desco.adapter.in.web.common;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.slf4j.MDC;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.availability.AvailabilityChangeEvent;
import org.springframework.boot.availability.ReadinessState;
import org.springframework.context.event.EventListener;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.util.UUID;

@Component
@Order(Ordered.HIGHEST_PRECEDENCE)
public class CorrelationIdFilter
        extends OncePerRequestFilter {

    private static final Logger LOG = LoggerFactory.getLogger(CorrelationIdFilter.class);

    public static final String HEADER =
            "X-Correlation-Id";

    private static final String ATTRIBUTE =
            CorrelationIdFilter.class.getName()
                    + ".CORRELATION_ID";

    private volatile boolean startupComplete;

    @EventListener
    public void onReadinessChange(AvailabilityChangeEvent<ReadinessState> event) {
        if (event.getState() == ReadinessState.ACCEPTING_TRAFFIC) {
            startupComplete = true;
        }
    }

    @Override
    protected void doFilterInternal(
            HttpServletRequest request,
            HttpServletResponse response,
            FilterChain filterChain
    ) throws ServletException, IOException {

        UUID correlationId =
                parseOrGenerate(
                        request.getHeader(HEADER)
                );

        request.setAttribute(
                ATTRIBUTE,
                correlationId
        );

        response.setHeader(
                HEADER,
                correlationId.toString()
        );

        String uri = request.getRequestURI();
        String method = request.getMethod();
        boolean healthProbe = ("GET".equals(method) || "HEAD".equals(method))
                && (request.getContextPath() + "/actuator/health/readiness").equals(uri);
        boolean startupProbe = healthProbe && !startupComplete;

        long started = System.nanoTime();
        int statusOnFailure = 500;
        try (MDC.MDCCloseable ignored = MDC.putCloseable(
                "correlationId", correlationId.toString())) {
            try {
                filterChain.doFilter(request, response);
                statusOnFailure = response.getStatus();
            } finally {
                long durationMs = (System.nanoTime() - started) / 1_000_000;
                String result = statusOnFailure >= 400 ? "ERROR" : "EXITOSO";
                if (healthProbe && statusOnFailure == 200) {
                    LOG.debug(">> [HEALTH CHECK] metodo={} endpoint={} status={} "
                                    + "duracionMs={} correlacionId={}",
                            method, uri, statusOnFailure, durationMs, correlationId);
                } else if (startupProbe && statusOnFailure == 503) {
                    LOG.debug(">> [HEALTH CHECK ARRANQUE] metodo={} endpoint={} status={} "
                                    + "duracionMs={} correlacionId={}",
                            method, uri, statusOnFailure, durationMs, correlationId);
                } else if (statusOnFailure >= 500) {
                    LOG.error(">> [HTTP {}] metodo={} endpoint={} status={} "
                                    + "duracionMs={} correlacionId={}",
                            result, request.getMethod(), request.getRequestURI(),
                            statusOnFailure, durationMs, correlationId);
                } else if (statusOnFailure >= 400) {
                    LOG.warn(">> [HTTP {}] metodo={} endpoint={} status={} "
                                    + "duracionMs={} correlacionId={}",
                            result, request.getMethod(), request.getRequestURI(),
                            statusOnFailure, durationMs, correlationId);
                } else {
                    LOG.info(">> [HTTP {}] metodo={} endpoint={} status={} "
                                    + "duracionMs={} correlacionId={}",
                            result, request.getMethod(), request.getRequestURI(),
                            statusOnFailure, durationMs, correlationId);
                }
            }
        }
    }

    public static UUID correlationId(
            HttpServletRequest request
    ) {
        Object value =
                request.getAttribute(ATTRIBUTE);

        if (value instanceof UUID uuid) {
            return uuid;
        }

        return UUID.randomUUID();
    }

    private UUID parseOrGenerate(String value) {
        try {
            return value == null || value.isBlank()
                    ? UUID.randomUUID()
                    : UUID.fromString(value);
        } catch (IllegalArgumentException exception) {
            return UUID.randomUUID();
        }
    }
}
