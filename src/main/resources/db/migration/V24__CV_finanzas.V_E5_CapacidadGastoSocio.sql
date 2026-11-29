-- Definición vigente de finanzas.V_E5_CapacidadGastoSocio (origen V888__CV_finanzas.V_E5_CapacidadGastoSocio.sql).
IF OBJECT_ID(N'[finanzas].[V_E5_CapacidadGastoSocio]') IS NOT NULL
BEGIN
    DROP VIEW [finanzas].[V_E5_CapacidadGastoSocio];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Venta efectiva y cobertura de gastos por participante, sin anticipar ventas.
CREATE VIEW finanzas.V_E5_CapacidadGastoSocio
AS
    SELECT P.campania_venta_id AS campaniaId,
           P.participacion_campania_socio_id AS participacionId,
           V.kilos, V.ventaBruta, V.ventaEfectiva,
           G.gastosAprobados,
           CONVERT(DECIMAL(28,4), V.ventaEfectiva-G.gastosAprobados-C.cargos-
               CONVERT(DECIMAL(28,4), COALESCE(SUM(CASE AJ.tipo_ajuste
                   WHEN 'DESCUENTO_PORCENTAJE' THEN ROUND(V.ventaBruta*COALESCE(AJ.porcentaje_ajuste,0)/100.0,4)
                   WHEN 'DESCUENTO_MONTO' THEN COALESCE(AJ.monto_ajuste,0) ELSE 0 END),0))) AS capacidad
    FROM comercial.ParticipacionCampaniaSocio P
    CROSS APPLY (
        SELECT CONVERT(DECIMAL(28,3), COALESCE(SUM(D.kilogramos),0)) AS kilos,
               CONVERT(DECIMAL(28,4), COALESCE(SUM(D.kilogramos*D.precio_base),0)) AS ventaBruta,
               CONVERT(DECIMAL(28,4), COALESCE(SUM(D.importe),0)) AS ventaEfectiva
        FROM finanzas.V_E5_VentasConfirmadas D
        WHERE D.campaniaId=P.campania_venta_id AND D.participacionId=P.participacion_campania_socio_id
    ) V
    CROSS APPLY (
        SELECT CONVERT(DECIMAL(28,4), COALESCE(SUM(GP.importe_asignado),0)) AS gastosAprobados
        FROM finanzas.GastoProrrateoSocio GP
        JOIN finanzas.GastoCampania GC ON GC.gasto_campania_id=GP.gasto_campania_id
        WHERE GP.participacion_campania_socio_id=P.participacion_campania_socio_id
          AND GC.campania_venta_id=P.campania_venta_id AND GP.estado=1 AND GC.estado=1 AND GC.estado_proceso='APROBADO'
    ) G
    CROSS APPLY (
        SELECT CONVERT(DECIMAL(28,4), COALESCE(SUM(CI.importe),0)) AS cargos
        FROM comercial.CargoIndividualE4 CI
        JOIN comercial.JabaAsignacion JA ON JA.jaba_asignacion_id=CI.jaba_asignacion_id AND JA.estado=1
        JOIN comercial.OperativoSocio OS ON OS.operativo_socio_id=JA.operativo_socio_id
        WHERE OS.participacion_campania_socio_id=P.participacion_campania_socio_id AND CI.estado=1
    ) C
    LEFT JOIN comercial.AjustePrecioSocio AJ ON AJ.participacion_campania_socio_id=P.participacion_campania_socio_id
        AND AJ.estado=1 AND AJ.estado_ajuste='VIGENTE'
    WHERE P.estado=1 AND P.estado_participacion='ACTIVO'
    GROUP BY P.campania_venta_id,P.participacion_campania_socio_id,V.kilos,V.ventaBruta,
             V.ventaEfectiva,G.gastosAprobados,C.cargos;
GO
