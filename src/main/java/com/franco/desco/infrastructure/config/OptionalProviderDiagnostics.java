package com.franco.desco.infrastructure.config;

import com.franco.desco.application.identity.port.out.IdentityProviderPort;
import com.franco.desco.application.shared.service.EmailValidationService;
import com.franco.desco.domain.identity.IdentityModels.DocumentType;
import com.franco.desco.domain.identity.IdentityModels.ProviderResult;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.core.env.Environment;
import org.springframework.stereotype.Component;

import java.util.Set;

/** Estado efectivo por proceso. Nunca se reactivan proveedores fallidos hasta reiniciar. */
@Component
@Order(Ordered.HIGHEST_PRECEDENCE)
public final class OptionalProviderDiagnostics implements ApplicationRunner {
    private static final Logger log = LoggerFactory.getLogger(OptionalProviderDiagnostics.class);
    private static final Set<String> TECHNICAL = Set.of("AUTH_ERROR", "AUTH_CONFIG_MISSING", "RATE_LIMIT",
            "TIMEOUT", "NETWORK_ERROR", "CLIENT_ERROR", "INVALID_ENDPOINT", "INVALID_RESPONSE",
            "PROVIDER_UNAVAILABLE", "INTERRUPTED", "PROVIDER_ERROR");
    private final Environment env;
    private final EmailValidationService email;
    private final IdentityProviderPort identity;
    private volatile String factilizaStatus = "NOT_TESTED";
    private boolean tested;

    public OptionalProviderDiagnostics(Environment env, EmailValidationService email, IdentityProviderPort identity) {
        this.env = env;
        this.email = email;
        this.identity = identity;
    }

    @Override
    public synchronized void run(ApplicationArguments args) {
        if (tested) return;
        tested = true;
        email.verifyAtStartup(!env.getProperty("app.email-validation.api-key", "").isBlank(),
                env.getProperty("app.email-validation.probe-valid", env.getProperty("app.mail.support-email", "")),
                env.getProperty("app.email-validation.probe-invalid", "desco-probe@example.invalid"));
        verifyFactiliza();
    }

    private void verifyFactiliza() {
        boolean configured = env.getProperty("app.factiliza.enabled", Boolean.class, false);
        if (!configured || env.getProperty("app.factiliza.token", "").isBlank()) {
            factilizaStatus = "DISABLED";
            log.info("[INTEGRACION] Factiliza estado=DISABLED enabled=false motivo={}",
                    configured ? "SIN_TOKEN" : "CONFIG_DESACTIVADA");
            return;
        }
        String dni = env.getProperty("app.factiliza.probe-dni", "").trim();
        if (!dni.matches("[0-9]{8}")) {
            disableFactiliza("DNI_PRUEBA_NO_CONFIGURADO");
            return;
        }
        var result = queryRaw(DocumentType.DNI, dni);
        boolean ok = result.exito() && result.encontrado() && result.datos() != null;
        log.info("[PRUEBA] Factiliza caso=DNI_AUTORIZADO esperado=ENCONTRADO obtenido={} codigo={}",
                ok ? "ENCONTRADO" : "NO_CONFIRMADO", safeCode(result.codigoError()));
        if (ok) {
            factilizaStatus = "UP";
            log.info("[INTEGRACION] Factiliza estado=UP enabled=true");
        } else disableFactiliza("PRUEBA_DNI_FALLIDA");
    }

    public boolean factilizaAvailable() { return "UP".equals(factilizaStatus); }
    public String factilizaStatus() { return factilizaStatus; }
    public String emailStatus() { return email.status(); }

    /** Las búsquedas de negocio pasan por esta puerta después de consultar primero SQL Server. */
    public synchronized ProviderResult queryFactiliza(DocumentType type, String document) {
        if (!factilizaAvailable()) return ProviderResult.error("PROVIDER_DISABLED");
        var result = queryRaw(type, document);
        String code = result.codigoError();
        if (!result.exito() && (code == null || TECHNICAL.contains(code) || code.matches("HTTP_(3[0-9]{2}|401|402|403|405|408|429|5[0-9]{2})"))) {
            disableFactiliza(safeCode(code));
        }
        return result;
    }

    private ProviderResult queryRaw(DocumentType type, String document) {
        try {
            var result = identity.query(type, document);
            return result == null ? ProviderResult.error("INVALID_RESPONSE") : result;
        } catch (RuntimeException ex) {
            log.warn("[INTEGRACION] Factiliza error={}", ex.getClass().getSimpleName());
            return ProviderResult.error("CLIENT_ERROR");
        }
    }

    private void disableFactiliza(String reason) {
        factilizaStatus = "DOWN";
        log.warn("[INTEGRACION] Factiliza estado=DOWN enabled=false motivo={} reactivacion=REINICIO", reason);
    }

    private static String safeCode(String code) {
        if (code == null) return "SIN_CODIGO";
        return TECHNICAL.contains(code) || code.matches("HTTP_[0-9]{3}") || "NOT_FOUND".equals(code)
                || "INCOMPLETE_PROVIDER_DATA".equals(code) ? code : "RESPUESTA_NO_CONFIRMADA";
    }
}
