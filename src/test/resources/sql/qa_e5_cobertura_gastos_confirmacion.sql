-- Ejecutar en DEV. Diagnóstico de recepciones y saldos sin modificar datos.
SET NOCOUNT ON;
DECLARE @camp BIGINT=2;
SELECT P.participacion_campania_socio_id AS participacionId,J.campania_jaba_plan_id AS planId,
       J.estado,J.recepcion_confirmada,J.cantidad AS asignadas,
       R.registradas,R.kilos,R.ventaPotencial,R.preciosPendientes,
       COALESCE(V.ventaEfectiva,0) AS ventaConfirmada,COALESCE(V.gastosAprobados,0) AS gastos,
       COALESCE(V.capacidad,0) AS coberturaRestante
FROM comercial.ParticipacionCampaniaSocio P WITH (NOLOCK)
JOIN comercial.CampaniaJabaPlan J WITH (NOLOCK) ON J.participacion_campania_socio_id=P.participacion_campania_socio_id AND J.activo=1
LEFT JOIN finanzas.V_E5_CapacidadGastoSocio V ON V.participacionId=P.participacion_campania_socio_id AND V.campaniaId=@camp
OUTER APPLY (
    SELECT COUNT_BIG(1) AS registradas,COALESCE(SUM(R.peso_neto_kg),0) AS kilos,
           ROUND(COALESCE(SUM(R.peso_neto_kg*X.precio_final_kg),0),2) AS ventaPotencial,
           COALESCE(SUM(CASE WHEN R.peso_neto_kg>0 AND X.campania_jaba_recepcion_id IS NULL THEN 1 ELSE 0 END),0) AS preciosPendientes
    FROM comercial.CampaniaJabaRecepcion R WITH (NOLOCK)
    LEFT JOIN comercial.CampaniaJabaPrecioSancion X WITH (NOLOCK) ON X.campania_jaba_recepcion_id=R.campania_jaba_recepcion_id
    WHERE R.campania_jaba_plan_id=J.campania_jaba_plan_id
) R
WHERE P.campania_venta_id=@camp AND P.estado=1
ORDER BY J.recepcion_confirmada,P.participacion_campania_socio_id;

DECLARE @cobros DECIMAL(19,4),@gastos DECIMAL(19,4),@pagos DECIMAL(19,4),@ventas DECIMAL(19,4);
SELECT @ventas=ROUND(COALESCE(SUM(V.importe),0),2) FROM finanzas.V_CobroComprador_VentasConfirmadas V WHERE V.campaniaId=@camp AND V.moneda='PEN';
SELECT @cobros=COALESCE(SUM(C.importe),0) FROM finanzas.CobroComprador C WITH (NOLOCK) WHERE C.campania_venta_id=@camp AND C.estado=1 AND C.estado_proceso='CONFIRMADO' AND C.moneda='PEN';
SELECT @gastos=COALESCE(SUM(G.importe),0) FROM finanzas.GastoCampania G WITH (NOLOCK) WHERE G.campania_venta_id=@camp AND G.estado=1 AND G.estado_proceso='APROBADO';
SELECT @pagos=COALESCE(SUM(P.importe),0) FROM finanzas.PagoSocio P WITH (NOLOCK)
JOIN finanzas.LiquidacionSocio L WITH (NOLOCK) ON L.liquidacion_socio_id=P.liquidacion_socio_id
JOIN comercial.ParticipacionCampaniaSocio S WITH (NOLOCK) ON S.participacion_campania_socio_id=L.participacion_campania_socio_id
WHERE S.campania_venta_id=@camp AND P.estado=1 AND P.estado_proceso='CONFIRMADO';
SELECT @ventas AS ventas,@cobros AS cobros,@ventas-@cobros AS saldoComprador,@gastos AS gastos,
       @pagos AS pagos,@cobros-@gastos-@pagos AS fondosDisponibles;
-- Caso exportado: plan 14 con 6 jabas, 44.4 kg y S/85.36 de venta potencial.
-- Confirmar en la pantalla solo tras verificar pesajes, cobrar el importe real y pagar los saldos autorizados.
-- QA funcional: antes del primer pago, un gasto IGUAL se reparte solo entre ventas positivas;
-- una recepción de 0 kg no recibe cuota; las cuotas que exceden la capacidad se rechazan;
-- al confirmar otra recepción, recalcular propuesta pendiente; no modificar repartos aprobados.
