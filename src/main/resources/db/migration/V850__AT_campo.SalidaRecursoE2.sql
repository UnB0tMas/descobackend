-- Conserva la condición declarada por el técnico al recibir los bienes.
IF COL_LENGTH(N'campo.SalidaRecursoE2', N'observacion_recepcion') IS NULL
BEGIN
    ALTER TABLE campo.SalidaRecursoE2 ADD observacion_recepcion NVARCHAR(500) NULL;
END;
GO
