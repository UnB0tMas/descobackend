package com.franco.desco.adapter.out.persistence.planta.clinical;

import com.franco.desco.application.planta.ia.*;
import com.franco.desco.application.shared.*;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;
import tools.jackson.databind.json.JsonMapper;

@Repository
public final class E3IaRepository extends E3ClinicalSqlOperation implements IaRepository {
    public E3IaRepository(JdbcTemplate jdbc, JsonMapper json) {
        super(jdbc, json, "analisisIA", "prod.PA_E3_AnalisisIA_Ejecutar");
    }

    @Override
    public PersistenceResult<Object> execute(IaTypes.Scope s, Object body, SessionIdentity identity, RequestMetadata metadata) {
        return execute(s.uotId(), s.convenioId(), s.predioId(), s.parcelaCultivoId(), s.plantaId(), null, body, identity, metadata);
    }
}
