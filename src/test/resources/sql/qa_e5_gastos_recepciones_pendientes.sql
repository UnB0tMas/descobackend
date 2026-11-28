-- Diagnóstico de campaña DEV: sin alterar pagos, gastos o cobros.
DECLARE @campania BIGINT = 2;
SELECT P.participacion_campania_socio_id AS participacionId,
       J.campania_jaba_plan_id AS planId,
       J.estado AS estadoJabas, J.recepcion_confirmada AS recepcionConfirmada,
       J.cantidad AS jabasAsignadas, COALESCE(R.cantidad,0) AS jabasRegistradas,
       COALESCE(V.venta,0) AS ventaConfirmada, COALESCE(G.cuota,0) AS gastoAsignado,
       L.liquidacion_socio_id AS liquidacionId, L.estado_proceso AS estadoLiquidacion,
       L.importe_neto AS neto
FROM comercial.ParticipacionCampaniaSocio P
LEFT JOIN comercial.CampaniaJabaPlan J ON J.participacion_campania_socio_id=P.participacion_campania_socio_id AND J.activo=1
OUTER APPLY (SELECT COUNT_BIG(1) cantidad FROM comercial.CampaniaJabaRecepcion R WHERE R.campania_jaba_plan_id=J.campania_jaba_plan_id) R
OUTER APPLY (SELECT SUM(V.importe) venta FROM finanzas.V_E5_VentasConfirmadas V WHERE V.campaniaId=@campania AND V.participacionId=P.participacion_campania_socio_id) V
OUTER APPLY (SELECT SUM(GP.importe_asignado) cuota FROM finanzas.GastoProrrateoSocio GP
    JOIN finanzas.GastoCampania G ON G.gasto_campania_id=GP.gasto_campania_id
    WHERE GP.participacion_campania_socio_id=P.participacion_campania_socio_id AND GP.estado=1 AND G.estado=1 AND G.estado_proceso='APROBADO') G
OUTER APPLY (SELECT TOP (1) L.liquidacion_socio_id,L.estado_proceso,L.importe_neto
    FROM finanzas.LiquidacionSocio L WHERE L.participacion_campania_socio_id=P.participacion_campania_socio_id AND L.estado=1 AND L.estado_proceso<>'ANULADA' ORDER BY L.version DESC) L
WHERE P.campania_venta_id=@campania AND P.estado=1
ORDER BY P.participacion_campania_socio_id;
DECLARE @ventas DECIMAL(19,4),@cobros DECIMAL(19,4),@gastos DECIMAL(19,4),@pagos DECIMAL(19,4),@neto DECIMAL(19,4);
SELECT @ventas=ROUND(COALESCE(SUM(importe),0),2) FROM finanzas.V_CobroComprador_VentasConfirmadas WHERE campaniaId=@campania AND moneda='PEN';
SELECT @cobros=COALESCE(SUM(importe),0) FROM finanzas.CobroComprador WHERE campania_venta_id=@campania AND estado=1 AND estado_proceso='CONFIRMADO' AND moneda='PEN';
SELECT @gastos=COALESCE(SUM(importe),0) FROM finanzas.GastoCampania WHERE campania_venta_id=@campania AND estado=1 AND estado_proceso='APROBADO';
SELECT @pagos=COALESCE(SUM(P.importe),0) FROM finanzas.PagoSocio P JOIN finanzas.LiquidacionSnapshotE5 S ON S.liquidacion_socio_id=P.liquidacion_socio_id WHERE S.campania_venta_id=@campania AND P.estado=1 AND P.estado_proceso='CONFIRMADO';
SELECT @neto=COALESCE(SUM(L.importe_neto),0) FROM finanzas.LiquidacionSocio L JOIN comercial.ParticipacionCampaniaSocio P ON P.participacion_campania_socio_id=L.participacion_campania_socio_id WHERE P.campania_venta_id=@campania AND L.estado=1 AND L.estado_proceso IN ('APROBADA','PAGADA','PAGADA_PARCIAL');
SELECT @ventas AS ventasConfirmadas,@cobros AS cobrosConfirmados,@ventas-@cobros AS saldoComprador,@gastos AS gastosAprobados,@pagos AS pagosConfirmados,@cobros-@gastos-@pagos AS fondosDisponibles,@neto-@pagos AS saldoSocios,
    CASE WHEN @neto+@gastos>@cobros THEN @neto+@gastos-@cobros ELSE 0 END AS fondosFaltantes;
-- Caso observado: recepciones 12,13,14 devueltas sin confirmar. Validarlas en Proceso de venta,
-- cobrar solo la venta adicional efectiva y confirmar el cobro. No alterar pagos previos.
