package com.franco.desco.application.shared.port.out;

/** Consulta externa de entregabilidad; no confirma la propiedad del buzón. */
@FunctionalInterface
public interface EmailValidationPort {
    enum Result {
        VALID,
        INVALID,
        UNKNOWN,
        UNAVAILABLE
    }

    Result validate(String email);

    /** Diagnóstico real, sin reutilizar respuestas de la caché. */
    default Result probe(String email) { return validate(email); }

    /** Tiempo mínimo pendiente indicado por el proveedor (por ejemplo, Retry-After). */
    default long retryAfterMillis() { return 0L; }
}
