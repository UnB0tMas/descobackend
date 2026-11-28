-- Preserva al titular autorizado y distingue destinos incorporados durante el trabajo.
IF COL_LENGTH(N'campo.SalidaDestinoE2',N'titular_autorizado_id') IS NULL
BEGIN
    ALTER TABLE campo.SalidaDestinoE2 ADD titular_autorizado_id BIGINT NULL,
        incorporado_en_campo BIT NOT NULL CONSTRAINT DF_SalidaDestinoE2_Incorporado DEFAULT (0),
        motivo_incorporacion NVARCHAR(400) NULL;
END;
GO
-- Compatibilidad DEV: las salidas ya aprobadas se inicializan con el titular vigente.
UPDATE D SET titular_autorizado_id=campo.FN_SalidaPredio_Titular(D.predio_id)
FROM campo.SalidaDestinoE2 D
JOIN campo.SalidaE2 E ON E.salida_campo_id=D.salida_campo_id
WHERE E.convenio_id IS NULL AND E.fecha_aprobacion IS NOT NULL
    AND D.titular_autorizado_id IS NULL AND D.predio_id IS NOT NULL;
GO
