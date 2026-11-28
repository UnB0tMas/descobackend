-- Habilita metros en instalaciones que aún conservan la restricción histórica.
IF OBJECT_ID(N'logistica.CK_Suministro_Unidad',N'C') IS NOT NULL
BEGIN
    ALTER TABLE logistica.Suministro DROP CONSTRAINT CK_Suministro_Unidad;
    ALTER TABLE logistica.Suministro WITH CHECK ADD CONSTRAINT CK_Suministro_Unidad
        CHECK (unidad_medida IN ('OTRO','CAJA','PAQUETE','PAR','ML','L','G','KG','UND','M'));
END;
GO
