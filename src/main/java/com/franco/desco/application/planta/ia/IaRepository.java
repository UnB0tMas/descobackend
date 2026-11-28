package com.franco.desco.application.planta.ia;

import com.franco.desco.application.shared.*;

public interface IaRepository {
    PersistenceResult<Object> execute(IaTypes.Scope scope, Object body, SessionIdentity identity, RequestMetadata metadata);
}
