-- Desglose de la rendición física, independiente del consumo registrado en campo.
ALTER TABLE campo.SalidaRecursoE2 ADD
    cantidad_apta_declarada DECIMAL(14,3) NULL,
    consumo_adicional_declarado DECIMAL(14,3) NULL,
    cantidad_apta_validada DECIMAL(14,3) NULL,
    consumo_adicional_validado DECIMAL(14,3) NULL;
GO
ALTER TABLE campo.SalidaRecursoE2 WITH CHECK ADD CONSTRAINT CK_E2_RendicionDesglose CHECK (
    ((cantidad_apta_declarada IS NULL AND consumo_adicional_declarado IS NULL) OR
        (suministro_id IS NOT NULL AND cantidad_devuelta_declarada IS NOT NULL
         AND cantidad_apta_declarada IS NOT NULL AND consumo_adicional_declarado IS NOT NULL
         AND cantidad_apta_declarada BETWEEN 0 AND cantidad_devuelta_declarada
         AND consumo_adicional_declarado BETWEEN 0 AND cantidad_solicitada-cantidad_devuelta_declarada))
    AND
    ((cantidad_apta_validada IS NULL AND consumo_adicional_validado IS NULL) OR
        (suministro_id IS NOT NULL AND cantidad_devuelta_validada IS NOT NULL
         AND cantidad_apta_validada IS NOT NULL AND consumo_adicional_validado IS NOT NULL
         AND cantidad_apta_validada BETWEEN 0 AND cantidad_devuelta_validada
         AND consumo_adicional_validado BETWEEN 0 AND cantidad_solicitada-cantidad_devuelta_validada))
);
GO
