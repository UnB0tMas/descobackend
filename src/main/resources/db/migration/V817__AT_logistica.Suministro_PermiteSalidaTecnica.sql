-- La habilitación técnica es independiente de las existencias y de la venta.
IF COL_LENGTH(N'logistica.Suministro', N'permite_salida_tecnica') IS NULL
BEGIN
    ALTER TABLE logistica.Suministro ADD permite_salida_tecnica BIT NOT NULL
        CONSTRAINT DF_Suministro_PermiteSalidaTecnica DEFAULT (1);
END;
GO
