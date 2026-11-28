-- Documento opcional de un movimiento técnico; conserva el historial previo.
IF COL_LENGTH(N'logistica.SuministroMovimiento', N'archivo_sustento_id') IS NULL
BEGIN
    ALTER TABLE logistica.SuministroMovimiento ADD archivo_sustento_id BIGINT NULL;
END;
GO
IF OBJECT_ID(N'logistica.FK_SuministroMovimiento_ArchivoSustento', N'F') IS NULL
BEGIN
    ALTER TABLE logistica.SuministroMovimiento WITH CHECK
        ADD CONSTRAINT FK_SuministroMovimiento_ArchivoSustento
        FOREIGN KEY (archivo_sustento_id) REFERENCES archivo.Archivo(archivo_id);
END;
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'logistica.SuministroMovimiento') AND name = N'UX_SuministroMovimiento_ArchivoSustento')
BEGIN
    CREATE UNIQUE INDEX UX_SuministroMovimiento_ArchivoSustento
        ON logistica.SuministroMovimiento(archivo_sustento_id)
        WHERE archivo_sustento_id IS NOT NULL;
END;
GO
