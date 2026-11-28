-- Agrupa solicitudes nuevas sin modificar los identificadores históricos.
ALTER TABLE logistica.ProgramacionProducto ADD
    solicitud_grupo UNIQUEIDENTIFIER NULL,
    solicitud_hash VARBINARY(32) NULL,
    tipo_actividad VARCHAR(30) NULL;
GO
ALTER TABLE logistica.ProgramacionProducto WITH CHECK ADD CONSTRAINT CK_ProgramacionProducto_SolicitudUniversal CHECK (
    (solicitud_grupo IS NULL AND solicitud_hash IS NULL AND tipo_actividad IS NULL)
    OR (solicitud_grupo IS NOT NULL AND solicitud_hash IS NOT NULL AND tipo_actividad IS NOT NULL
        AND tipo_actividad IN ('ADMINISTRATIVA','CAPACITACION','CAMPANIA','FERIA_EVENTO','GESTION_PRODUCTIVA','CONSUMO_INTERNO','OTRA'))
);
GO
CREATE UNIQUE INDEX UX_ProgramacionProducto_GrupoProducto ON logistica.ProgramacionProducto(solicitud_grupo,producto_id)
    WHERE solicitud_grupo IS NOT NULL;
GO
