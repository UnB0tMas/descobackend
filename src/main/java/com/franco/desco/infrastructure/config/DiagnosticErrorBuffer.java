package com.franco.desco.infrastructure.config;

import ch.qos.logback.classic.Level;
import ch.qos.logback.classic.LoggerContext;
import ch.qos.logback.classic.spi.ILoggingEvent;
import ch.qos.logback.classic.spi.IThrowableProxy;
import ch.qos.logback.core.AppenderBase;
import org.slf4j.LoggerFactory;
import java.util.LinkedHashMap;
import java.util.Map;

/** Captura acotada: no reenvía mensajes, SQL, datos de usuarios, ni secretos. */
public final class DiagnosticErrorBuffer extends AppenderBase<ILoggingEvent> {
    private static final String NAME = "DESCO_DIAGNOSTIC_ERRORS";
    private static final int MAX_KEYS = 40;
    private static final Map<String, Long> ERRORS = new LinkedHashMap<>();
    private static long overflow;

    public static synchronized void install() {
        if (!(LoggerFactory.getILoggerFactory() instanceof LoggerContext context)) return;
        var root = context.getLogger(org.slf4j.Logger.ROOT_LOGGER_NAME);
        if (root.getAppender(NAME) != null) return;
        var appender = new DiagnosticErrorBuffer();
        appender.setContext(context);
        appender.setName(NAME);
        appender.start();
        root.addAppender(appender);
    }

    @Override protected void append(ILoggingEvent event) {
        if (!event.getLevel().isGreaterOrEqual(Level.ERROR)) return;
        String logger = event.getLoggerName();
        if (logger.startsWith("com.franco.desco.infrastructure.config.IntegrationHealth")
                || logger.startsWith("com.franco.desco.infrastructure.config.StartupFailureReporter")
                || logger.startsWith("com.franco.desco.infrastructure.config.Diagnostic")) return;
        IThrowableProxy cause = event.getThrowableProxy();
        String key = logger;
        if (cause != null) {
            key += " | " + cause.getClassName();
            var stack = cause.getStackTraceElementProxyArray();
            if (stack != null && stack.length > 0) {
                var frame = stack[0].getStackTraceElement();
                key += " | " + frame.getClassName() + ":" + frame.getLineNumber();
            }
        }
        remember(key);
    }

    private static synchronized void remember(String key) {
        if (ERRORS.containsKey(key) || ERRORS.size() < MAX_KEYS) ERRORS.merge(key, 1L, Long::sum);
        else overflow++;
    }

    public record Batch(Map<String,Long> errors, long overflow) {
        public boolean empty() { return errors.isEmpty() && overflow == 0; }
        public String summary() {
            StringBuilder out = new StringBuilder();
            errors.forEach((key, count) -> out.append(count).append(" x ").append(key).append('\n'));
            if (overflow > 0) out.append("Otros eventos: ").append(overflow).append('\n');
            return out.toString();
        }
    }

    public static synchronized Batch drain() {
        var batch = new Batch(new LinkedHashMap<>(ERRORS), overflow);
        ERRORS.clear(); overflow = 0;
        return batch;
    }

    public static synchronized void restore(Batch batch) {
        batch.errors().forEach((key, count) -> {
            if (ERRORS.containsKey(key) || ERRORS.size() < MAX_KEYS) ERRORS.merge(key, count, Long::sum);
            else overflow += count;
        });
        overflow += batch.overflow();
    }
}
