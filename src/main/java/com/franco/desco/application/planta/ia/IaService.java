package com.franco.desco.application.planta.ia;

import com.franco.desco.application.shared.*;
import org.springframework.stereotype.Service;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import java.util.Map;
import java.util.Set;

@Service
public final class IaService {
    private static final Logger LOG = LoggerFactory.getLogger(IaService.class);
    private static final Set<String> MODES = Set.of("general", "hojas", "tallos", "frutos");
    private final IaRepository repository;
    private final IaProof proof;

    public IaService(IaRepository repository, IaProof proof) {
        this.repository = repository;
        this.proof = proof;
    }

    public AppResult<IaTypes.Ticket> ticket(IaTypes.Scope scope, SessionIdentity id, RequestMetadata metadata) {
        var result = repository.execute(scope, Map.of("accion", "AUTORIZAR"), id, metadata);
        if (!result.exitoso()) return AppResult.error(AppStatus.fromHttp(result.httpSugerido(), AppStatus.FORBIDDEN), result.codigo(), result.mensaje());
        try {
            return AppResult.ok("IA_OK", "Acceso autorizado.", proof.issue(scope, id));
        } catch (RuntimeException ex) {
            LOG.error(">> IA ERROR TECNICO accion=AUTORIZAR", ex);
            return AppResult.error(AppStatus.SERVICE_UNAVAILABLE, "IA_NO_DISPONIBLE", "El análisis no está disponible.");
        }
    }

    public AppResult<Object> list(IaTypes.Scope scope, SessionIdentity id, RequestMetadata metadata) {
        return ApplicationResults.ok(repository.execute(scope, Map.of("accion", "LISTAR"), id, metadata), "IA_OK", "IA_ERROR", AppStatus.BAD_REQUEST);
    }

    public AppResult<Object> save(IaTypes.Scope scope, IaTypes.Review review, SessionIdentity id, RequestMetadata metadata) {
        try {
            var claims = proof.verify(review.comprobante(), scope, id);
            var report = claims.path("informe");
            String mode = report.path("modo").asString();
            if (!MODES.contains(mode) || report.path("resumen").path("fotogramas_autorizados").asInt() <= 0)
                return AppResult.error(AppStatus.BAD_REQUEST, "IA_SIN_RESULTADO", "Realice un análisis válido antes de guardar.");
            return ApplicationResults.ok(repository.execute(scope, Map.of("accion", "REGISTRAR",
                    "analisisId", claims.path("analisis").asString(), "modo", mode,
                    "informe", report, "resultado", review.resultado().trim(),
                    "archivoIds", review.archivoIds() == null ? java.util.List.of() : review.archivoIds()), id, metadata), "IA_OK", "IA_ERROR", AppStatus.BAD_REQUEST);
        } catch (IllegalArgumentException ex) {
            LOG.warn(">> IA ERROR FUNCIONAL accion=REGISTRAR detalle={}", ex.getClass().getSimpleName());
            return AppResult.error(AppStatus.BAD_REQUEST, "IA_INVALIDO", "El resultado no es válido o ha vencido.");
        } catch (RuntimeException ex) {
            LOG.error(">> IA ERROR TECNICO accion=REGISTRAR", ex);
            return AppResult.error(AppStatus.SERVICE_UNAVAILABLE, "IA_NO_DISPONIBLE", "No se pudo guardar el resultado.");
        }
    }
}
