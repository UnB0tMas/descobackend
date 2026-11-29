package com.franco.desco.adapter.in.web.common;

import ch.qos.logback.classic.Level;
import ch.qos.logback.classic.Logger;
import ch.qos.logback.classic.spi.ILoggingEvent;
import ch.qos.logback.core.read.ListAppender;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.slf4j.LoggerFactory;
import org.springframework.boot.availability.AvailabilityChangeEvent;
import org.springframework.boot.availability.ReadinessState;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.mock.web.MockHttpServletResponse;

import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class CorrelationIdFilterTest {
    private static final String READINESS = "/actuator/health/readiness";
    private final CorrelationIdFilter filter = new CorrelationIdFilter();
    private final Logger logger = (Logger) LoggerFactory.getLogger(CorrelationIdFilter.class);
    private final ListAppender<ILoggingEvent> appender = new ListAppender<>();
    private Level originalLevel;

    @BeforeEach
    void attachLogger() {
        originalLevel = logger.getLevel();
        logger.setLevel(Level.DEBUG);
        appender.start();
        logger.addAppender(appender);
    }

    @AfterEach
    void detachLogger() {
        logger.detachAppender(appender);
        appender.stop();
        logger.setLevel(originalLevel);
    }

    private void markReady() {
        filter.onReadinessChange(new AvailabilityChangeEvent<>(this, ReadinessState.ACCEPTING_TRAFFIC));
    }

    private void request(String path, int status, Level expected) throws Exception {
        var req = new MockHttpServletRequest("GET", path);
        var res = new MockHttpServletResponse();
        appender.list.clear();
        filter.doFilter(req, res, (request, response) -> ((HttpServletResponse) response).setStatus(status));
        assertThat(res.getStatus()).isEqualTo(status);
        assertThat(res.getHeader(CorrelationIdFilter.HEADER)).isNotBlank();
        assertThat(appender.list).hasSize(1);
        assertThat(appender.list.getFirst().getLevel()).isEqualTo(expected);
    }

    @Test
    void readinessDuranteArranqueNoGeneraAlerta() throws Exception {
        request(READINESS, 503, Level.DEBUG);
    }

    @Test
    void readinessExitosoNoSaturaConsola() throws Exception {
        markReady();
        request(READINESS, 200, Level.DEBUG);
    }

    @Test
    void readinessFallidoDespuesDelArranqueEsError() throws Exception {
        markReady();
        filter.onReadinessChange(new AvailabilityChangeEvent<>(this, ReadinessState.REFUSING_TRAFFIC));
        request(READINESS, 503, Level.ERROR);
    }

    @Test
    void erroresRealesNoSeOcultan() throws Exception {
        request(READINESS, 500, Level.ERROR);
        request("/api/v1/system/ping", 503, Level.ERROR);
        request("/api/v1/system/ping", 401, Level.WARN);
    }

    @Test
    void excepcionEnReadinessSePropagaYSeRegistra() {
        var req = new MockHttpServletRequest("GET", READINESS);
        var res = new MockHttpServletResponse();
        assertThatThrownBy(() -> filter.doFilter(req, res, (request, response) -> {
            throw new IOException("Fallo de prueba");
        })).isInstanceOf(IOException.class);
        assertThat(appender.list).hasSize(1);
        assertThat(appender.list.getFirst().getLevel()).isEqualTo(Level.ERROR);
    }
}
