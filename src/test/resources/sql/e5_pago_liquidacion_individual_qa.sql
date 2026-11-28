-- DEV: diagnóstico de la liquidación afectada y prueba reversible del primer pago.
-- Ejecutar en SQL Server DEV después de las migraciones. No registra pagos reales.
SET NOCOUNT ON;
DECLARE @liquidacionId BIGINT=10, @probarTrigger BIT=0;
DECLARE @campaniaId BIGINT,@importe DECIMAL(19,4),@usuario BIGINT;
SELECT @campaniaId=P.campania_venta_id,@importe=L.importe_neto,@usuario=S.aprobado_por
FROM finanzas.LiquidacionSocio L
JOIN comercial.ParticipacionCampaniaSocio P ON P.participacion_campania_socio_id=L.participacion_campania_socio_id
LEFT JOIN finanzas.LiquidacionSnapshotE5 S ON S.liquidacion_socio_id=L.liquidacion_socio_id
WHERE L.liquidacion_socio_id=@liquidacionId;
IF @campaniaId IS NULL THROW 51000,N'No existe la liquidación indicada.',1;
SELECT C.campania_venta_id,C.estado_proceso,C.fecha_inicio,C.fecha_fin,
       COALESCE(B.cobrado,0) cobrado,COALESCE(G.gastos,0) gastos,
       COALESCE(P.pagado,0) pagado,
       COALESCE(B.cobrado,0)-COALESCE(G.gastos,0)-COALESCE(P.pagado,0) fondosDisponibles
FROM comercial.CampaniaVenta C
OUTER APPLY (SELECT SUM(importe) cobrado FROM finanzas.CobroComprador WHERE campania_venta_id=C.campania_venta_id AND estado=1 AND estado_proceso='CONFIRMADO') B
OUTER APPLY (SELECT SUM(importe) gastos FROM finanzas.GastoCampania WHERE campania_venta_id=C.campania_venta_id AND estado=1 AND estado_proceso='APROBADO') G
OUTER APPLY (SELECT SUM(PG.importe) pagado FROM finanzas.PagoSocio PG JOIN finanzas.LiquidacionSnapshotE5 S ON S.liquidacion_socio_id=PG.liquidacion_socio_id WHERE S.campania_venta_id=C.campania_venta_id AND PG.estado=1 AND PG.estado_proceso='CONFIRMADO') P
WHERE C.campania_venta_id=@campaniaId;
SELECT L.liquidacion_socio_id,L.participacion_campania_socio_id,L.version,L.estado_proceso,L.importe_neto,
       COALESCE(Q.pagado,0) pagado,L.importe_neto-COALESCE(Q.pagado,0) saldo
FROM finanzas.LiquidacionSocio L
JOIN comercial.ParticipacionCampaniaSocio P ON P.participacion_campania_socio_id=L.participacion_campania_socio_id
OUTER APPLY (SELECT SUM(PG.importe) pagado FROM finanzas.PagoSocio PG WHERE PG.liquidacion_socio_id=L.liquidacion_socio_id AND PG.estado=1 AND PG.estado_proceso='CONFIRMADO') Q
WHERE P.campania_venta_id=@campaniaId AND L.estado=1
ORDER BY L.participacion_campania_socio_id,L.version DESC;
SELECT numero_error,procedimiento,linea,codigo,fecha_utc,correlacion_id
FROM auditoria.ErrorBaseDatos
WHERE correlacion_id='cbc8c735-c5db-4b3c-8d6d-43d76bddb1bb' OR codigo LIKE 'E5_PAGO_%'
ORDER BY fecha_utc DESC;
-- Activar solo si la liquidación está aprobada, sin pagos, y la campaña dispone de fondos.
IF @probarTrigger=1
BEGIN
    IF @@TRANCOUNT<>0 THROW 51000,N'Ejecute la prueba sin una transacción externa.',1;
    IF @usuario IS NULL OR @importe<=0 OR NOT EXISTS(
        SELECT 1 FROM finanzas.LiquidacionSocio L WHERE L.liquidacion_socio_id=@liquidacionId AND L.estado=1 AND L.estado_proceso='APROBADA'
    ) OR EXISTS (SELECT 1 FROM finanzas.PagoSocio P WHERE P.liquidacion_socio_id=@liquidacionId AND P.estado=1 AND P.estado_proceso IN ('REGISTRADO','CONFIRMADO'))
        THROW 51000,N'Seleccione una liquidación aprobada sin pagos previos.',1;
    BEGIN TRY
        BEGIN TRANSACTION;
        INSERT finanzas.PagoSocio(liquidacion_socio_id,fecha_hora,importe,medio_pago,numero_operacion,estado_proceso,estado,fecha_confirmacion,usuario_confirmacion_id)
        VALUES(@liquidacionId,SYSUTCDATETIME(),@importe,'EFECTIVO',NULL,'CONFIRMADO',1,SYSUTCDATETIME(),@usuario);
        IF NOT EXISTS(SELECT 1 FROM finanzas.LiquidacionSocio WHERE liquidacion_socio_id=@liquidacionId AND estado_proceso='PAGADA')
            THROW 51000,N'La transición a PAGADA no se completó.',1;
        ROLLBACK TRANSACTION;
        SELECT N'OK: primer pago y transición a PAGADA; prueba revertida.' resultado;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
-- QA de integración: pagar 3 aprobadas de 5; las otras 2 siguen calculadas.
-- Reintentar la misma clave: un solo pago y un solo beneficiario.
-- Intentar un pago duplicado, un pago sin fondos o modificar una liquidación pagada: rechazo.
-- Confirmar totales del tablero y que el cierre siga pendiente mientras existan obligaciones.
