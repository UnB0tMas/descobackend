-- Definición vigente de finanzas.TR_E5_Gasto_ValidaCobertura (origen V889__CTR_finanzas.TR_E5_Gasto_ValidaCobertura.sql).
IF OBJECT_ID(N'[finanzas].[TR_E5_Gasto_ValidaCobertura]') IS NOT NULL
BEGIN
    DROP TRIGGER [finanzas].[TR_E5_Gasto_ValidaCobertura];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- No aprobar gastos con cuotas sin venta efectiva o sin cobertura acumulada.
CREATE TRIGGER finanzas.TR_E5_Gasto_ValidaCobertura
ON finanzas.GastoCampania
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @aprobados TABLE (gastoId BIGINT PRIMARY KEY, campaniaId BIGINT, importe DECIMAL(19,4));
    INSERT @aprobados(gastoId,campaniaId,importe)
    SELECT I.gasto_campania_id,I.campania_venta_id,I.importe
    FROM inserted I
    LEFT JOIN deleted D ON D.gasto_campania_id=I.gasto_campania_id
    WHERE I.estado=1 AND I.estado_proceso='APROBADO'
      AND (D.gasto_campania_id IS NULL OR D.estado<>1 OR D.estado_proceso<>'APROBADO'
           OR D.importe<>I.importe OR D.campania_venta_id<>I.campania_venta_id);
    IF NOT EXISTS(SELECT 1 FROM @aprobados) RETURN;

    IF EXISTS (
        SELECT 1 FROM @aprobados G
        OUTER APPLY (SELECT COALESCE(SUM(GP.importe_asignado),0) AS cuotas
                     FROM finanzas.GastoProrrateoSocio GP
                     WHERE GP.gasto_campania_id=G.gastoId AND GP.estado=1) S
        WHERE S.cuotas<>G.importe OR G.importe<=0
    ) THROW 51615,N'La suma de las cuotas debe coincidir con el gasto.',1;

    IF EXISTS (
        SELECT 1 FROM @aprobados G
        JOIN finanzas.GastoProrrateoSocio GP ON GP.gasto_campania_id=G.gastoId AND GP.estado=1
        LEFT JOIN finanzas.V_E5_CapacidadGastoSocio V ON V.campaniaId=G.campaniaId
          AND V.participacionId=GP.participacion_campania_socio_id
        WHERE GP.importe_asignado<0 OR (GP.importe_asignado>0 AND
          (V.participacionId IS NULL OR V.kilos<=0 OR V.ventaEfectiva<=0 OR ROUND(V.capacidad,2)<0))
    ) THROW 51629,N'Hay cuotas sin venta confirmada o que superan el saldo del socio. Revise el reparto.',1;
END;
GO
