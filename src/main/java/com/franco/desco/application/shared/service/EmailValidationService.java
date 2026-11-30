package com.franco.desco.application.shared.service;

import com.franco.desco.application.shared.AppResult;
import com.franco.desco.application.shared.AppStatus;
import com.franco.desco.application.shared.port.out.EmailValidationPort;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;

import java.util.Locale;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.locks.ReentrantLock;
import java.util.function.LongSupplier;
import java.util.regex.Pattern;

/** Validación externa opcional: se habilita tras el diagnóstico de arranque. */
@Service
public final class EmailValidationService {
    private static final Logger log = LoggerFactory.getLogger(EmailValidationService.class);
    private static final Pattern SIMPLE_EMAIL = Pattern.compile("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$");
    private final EmailValidationPort provider;
    private final boolean configured;
    private static final long RECOVERY_DELAY_MS = 60_000L;
    private static final long MAX_RECOVERY_DELAY_MS = 900_000L;
    private final LongSupplier nanoTime;
    private final ReentrantLock validationLock = new ReentrantLock();
    private volatile String status;
    private String validProbe;
    private String invalidProbe;
    private long recoveryAt;

    @Autowired

    public EmailValidationService(EmailValidationPort provider,
            @Value("${app.email-validation.enabled:false}") boolean enabled) {
        this(provider, enabled, System::nanoTime);
    }

    EmailValidationService(EmailValidationPort provider, boolean enabled, LongSupplier nanoTime) {
        this.provider = provider;
        this.configured = enabled;
        this.nanoTime = nanoTime;
        this.status = enabled ? "NOT_TESTED" : "DISABLED";
    }

    public boolean enabled() { return "UP".equals(status); }
    public String status() { return status; }

    /** Diagnóstico inicial, una vez por proceso. */
    public synchronized void verifyAtStartup(boolean keyPresent, String validEmail, String invalidEmail) {
        if (!"NOT_TESTED".equals(status) && !"DISABLED".equals(status)) return;
        if (!configured || !keyPresent) {
            status = "DISABLED";
            log.info("[INTEGRACION] AbstractAPI estado={} enabled=false motivo={}", status,
                    !configured ? "CONFIG_DESACTIVADA" : "SIN_API_KEY");
            return;
        }
        if (validProbe != null || "DISABLED".equals(status)) return;
        validProbe = normalize(validEmail);
        invalidProbe = normalize(invalidEmail);
        if (!validFormat(validProbe) || !validFormat(invalidProbe) || validProbe.equals(invalidProbe)) {
            disable("PRUEBAS_MAL_CONFIGURADAS");
            return;
        }
        if (runProbes("ARRANQUE")) activate("ARRANQUE");
        else scheduleRecovery("PRUEBAS_INICIALES_FALLIDAS");
    }

    /** Solo una ronda de recuperación por incidente; no consume consultas mientras está esperando. */
    @Scheduled(initialDelay = 5000, fixedDelay = 5000)
    public void recoverIfDue() {
        if (!"RECOVERING".equals(status)) return;
        synchronized (this) {
            if (!"RECOVERING".equals(status) || nanoTime.getAsLong() - recoveryAt < 0) return;
            // A partir de aquí no se programan más intentos si esta ronda falla.
            log.info("[INTEGRACION] AbstractAPI fase=RECUPERACION prueba=INICIO enabled=false");
            if (runProbes("RECUPERACION")) activate("RECUPERACION");
            else disable("PRUEBA_RECUPERACION_FALLIDA");
        }
    }

    private boolean runProbes(String phase) {
        var positive = query(validProbe, true);
        log.info("[PRUEBA] AbstractAPI fase={} caso=CORREO_REAL esperado=VALID obtenido={}", phase, positive);
        if (positive != EmailValidationPort.Result.VALID) {
            log.warn("[PRUEBA] AbstractAPI fase={} caso=CORREO_FALSO omitido=CONTROL_POSITIVO_FALLIDO", phase);
            return false;
        }
        var negative = query(invalidProbe, true);
        log.info("[PRUEBA] AbstractAPI fase={} caso=CORREO_FALSO esperado=INVALID obtenido={}", phase, negative);
        return negative == EmailValidationPort.Result.INVALID;
    }

    private void activate(String phase) {
        status = "UP";
        log.info("[INTEGRACION] AbstractAPI estado=UP enabled=true fase={}", phase);
    }

    private void scheduleRecovery(String reason) {
        long delay;
        try { delay = Math.max(RECOVERY_DELAY_MS, provider.retryAfterMillis()); }
        catch (RuntimeException ex) { disable("ERROR_CONSULTANDO_ESPERA"); return; }
        if (delay > MAX_RECOVERY_DELAY_MS || validProbe == null || invalidProbe == null) {
            disable("RECUPERACION_NO_PROGRAMADA");
            return;
        }
        recoveryAt = nanoTime.getAsLong() + TimeUnit.MILLISECONDS.toNanos(delay);
        status = "RECOVERING";
        log.warn("[INTEGRACION] AbstractAPI estado=RECOVERING enabled=false motivo={} pruebaEnMs={}", reason, delay);
    }

    /** Null permite continuar. La recuperación bloquea solo las operaciones que necesitan correo. */
    public <T> AppResult<T> required(String email) {
        if ("RECOVERING".equals(status) || "NOT_TESTED".equals(status)) return busy();
        if (!enabled()) return null;
        if (email == null || email.isBlank()) return AppResult.error(AppStatus.BAD_REQUEST,
                "CORREO_REQUERIDO", "Ingrese un correo electrónico.");
        return check(email);
    }

    public <T> AppResult<T> ifProvided(String email) {
        if (email == null) return null;
        return required(email);
    }

    private <T> AppResult<T> check(String email) {
        if (!validationLock.tryLock()) return busy();
        try {
            // Revalidar el estado después de tomar el lock; no consultar durante recuperación.
            if ("RECOVERING".equals(status) || "NOT_TESTED".equals(status)) return busy();
            if (!enabled()) return null;
            String normalized = normalize(email);
            if (!validFormat(normalized)) return AppResult.error(AppStatus.BAD_REQUEST,
                    "CORREO_NO_VALIDO", "Ingrese un correo válido.");
            var result = query(normalized, false);
            if (result == EmailValidationPort.Result.INVALID) return AppResult.error(AppStatus.BAD_REQUEST,
                    "CORREO_NO_NOTIFICABLE", "Ingrese otro correo activo.");
            if (result == EmailValidationPort.Result.UNAVAILABLE) {
                scheduleRecovery("ERROR_TECNICO_EN_OPERACION");
                // Si el proveedor exige una espera excesiva queda DOWN y se permite continuar.
                // Si se programó una recuperación, no guardar hasta que termine su prueba.
                return "RECOVERING".equals(status) ? busy() : null;
            }
            if (result == EmailValidationPort.Result.UNKNOWN) {
                log.warn("[INTEGRACION] AbstractAPI resultado=UNKNOWN validacion_externa=NO_CONFIRMADA continuar=true");
            }
            return null;
        } finally {
            validationLock.unlock();
        }
    }

    private <T> AppResult<T> busy() {
        log.info("[INTEGRACION] AbstractAPI estado={} resultado=OCUPADO consultaAdicional=false", status);
        return AppResult.error(AppStatus.CONFLICT, "CORREO_VALIDACION_OCUPADA",
                "Validación de correo ocupada. Intente nuevamente.");
    }

    private EmailValidationPort.Result query(String email, boolean probe) {
        try {
            var result = probe ? provider.probe(email) : provider.validate(email);
            return result == null ? EmailValidationPort.Result.UNAVAILABLE : result;
        } catch (RuntimeException ex) {
            log.warn("[INTEGRACION] AbstractAPI error={}", ex.getClass().getSimpleName());
            return EmailValidationPort.Result.UNAVAILABLE;
        }
    }

    private void disable(String reason) {
        status = "DOWN";
        log.warn("[INTEGRACION] AbstractAPI estado=DOWN enabled=false motivo={} reactivacion=REINICIO", reason);
    }

    private static String normalize(String email) {
        return email == null ? "" : email.trim().toLowerCase(Locale.ROOT);
    }

    private static boolean validFormat(String email) {
        return email.length() <= 254 && SIMPLE_EMAIL.matcher(email).matches();
    }
}
