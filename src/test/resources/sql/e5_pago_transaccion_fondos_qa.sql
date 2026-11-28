-- DEV: diagnóstico y prueba del contrato de pago sin crear cobros ficticios.
-- Para la prueba activa, indique una sesión vigente y cambie @ejecutar a 1.
-- La prueba activa ejecuta el PA dentro de una transacción y la revierte.
SET NOCOUNT ON;
DECLARE @liq BIGINT=10,@camp BIGINT,@beneficiario BIGINT,@importe DECIMAL(19,4),
        @sesionPublicaId UNIQUEIDENTIFIER=NULL,@ejecutar BIT=0;
SELECT @camp=PC.campania_venta_id,@importe=L.importe_neto,@beneficiario=SA.socio_id
FROM finanzas.LiquidacionSocio L
JOIN comercial.ParticipacionCampaniaSocio PC ON PC.participacion_campania_socio_id=L.participacion_campania_socio_id
JOIN org.SocioAsociacion SA ON SA.socio_asociacion_id=PC.socio_asociacion_id
WHERE L.liquidacion_socio_id=@liq AND L.estado=1;
IF @camp IS NULL THROW 51000,N'No se encontró la liquidación.',1;
DECLARE @cobrado DECIMAL(28,4),@gastos DECIMAL(28,4),@pagado DECIMAL(28,4);
SELECT @cobrado=COALESCE(SUM(B.importe),0) FROM finanzas.CobroComprador B
WHERE B.campania_venta_id=@camp AND B.estado=1 AND B.estado_proceso='CONFIRMADO';
SELECT @gastos=COALESCE(SUM(G.importe),0) FROM finanzas.GastoCampania G
WHERE G.campania_venta_id=@camp AND G.estado=1 AND G.estado_proceso='APROBADO';
SELECT @pagado=COALESCE(SUM(P.importe),0) FROM finanzas.PagoSocio P
JOIN finanzas.LiquidacionSnapshotE5 S ON S.liquidacion_socio_id=P.liquidacion_socio_id
WHERE S.campania_venta_id=@camp AND P.estado=1 AND P.estado_proceso='CONFIRMADO';
SELECT @camp campaniaId,@liq liquidacionId,@cobrado cobrado,@gastos gastos,@pagado pagado,
       @importe importe,@cobrado-@gastos-@pagado fondos,
       CASE WHEN @importe+@gastos+@pagado>@cobrado THEN @importe+@gastos+@pagado-@cobrado ELSE 0 END faltante;
SELECT E.numero_error,E.procedimiento,E.linea,E.codigo,E.correlacion_id,E.mensaje_sql
FROM auditoria.ErrorBaseDatos E WHERE E.codigo LIKE 'E5_PAGO_%' ORDER BY E.fecha_utc DESC;
IF @ejecutar=0 RETURN;
IF @sesionPublicaId IS NULL OR @@TRANCOUNT<>0 THROW 51000,N'Use una sesión autorizada y ejecute sin transacción previa.',1;
IF NOT EXISTS(SELECT 1 FROM finanzas.LiquidacionSocio L WHERE L.liquidacion_socio_id=@liq AND L.estado=1 AND L.estado_proceso='APROBADA')
 OR EXISTS(SELECT 1 FROM finanzas.PagoSocio P WHERE P.liquidacion_socio_id=@liq AND P.estado=1 AND P.estado_proceso IN('REGISTRADO','CONFIRMADO'))
 THROW 51000,N'Seleccione una liquidación aprobada sin pagos.',1;
DECLARE @corr UNIQUEIDENTIFIER=NEWID(),@sol UNIQUEIDENTIFIER=NEWID(),@clave UNIQUEIDENTIFIER=NEWID(),
        @json NVARCHAR(MAX),@datos NVARCHAR(MAX),@ok BIT,@mensaje NVARCHAR(300),@codigo VARCHAR(60),@http SMALLINT;
SET @json=(SELECT JSON_QUERY((SELECT @sesionPublicaId sesionPublicaId,@corr correlacionId,@sol solicitudId,
          @clave claveIdempotencia,N'127.0.0.1' ip,N'/qa/e5' endpoint FOR JSON PATH,WITHOUT_ARRAY_WRAPPER)) contexto,
          JSON_QUERY((SELECT @camp campaniaId,@liq liquidacionId FOR JSON PATH,WITHOUT_ARRAY_WRAPPER)) filtros,
          JSON_QUERY((SELECT @importe importe,'EFECTIVO' medioPago,@beneficiario beneficiarioPersonaId FOR JSON PATH,WITHOUT_ARRAY_WRAPPER)) datos
          FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
-- Sin fondos, probar la llamada real sin transacción exterior: debe responder 409 y no 266.
IF @importe+@gastos+@pagado>@cobrado
BEGIN
    EXEC finanzas.PA_E5_PagoBeneficiario_Ins_Confirmado @json,@datos OUTPUT,@ok OUTPUT,@mensaje OUTPUT,@codigo OUTPUT,@http OUTPUT;
    IF ISNULL(@ok,1)<>0 OR ISNULL(@http,0)<>409 OR ISNULL(@codigo,'')<>'E5_PAGO_51744' OR @@TRANCOUNT<>0
        THROW 51000,N'QA: el rechazo por falta de fondos no fue correcto.',1;
    IF EXISTS(SELECT 1 FROM finanzas.PagoSocio P WHERE P.liquidacion_socio_id=@liq AND P.estado=1 AND P.estado_proceso='CONFIRMADO')
        THROW 51000,N'QA: se registró un pago sin fondos.',1;
    SELECT @ok exitoso,@http http,@codigo codigo,@mensaje mensaje,@@TRANCOUNT transacciones;
    RETURN;
END;
-- Con fondos reales confirmados, verificar éxito, beneficiario e idempotencia; revertir QA.
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC finanzas.PA_E5_PagoBeneficiario_Ins_Confirmado @json,@datos OUTPUT,@ok OUTPUT,@mensaje OUTPUT,@codigo OUTPUT,@http OUTPUT;
    IF ISNULL(@ok,0)<>1 OR @@TRANCOUNT<>1 THROW 51000,N'QA: el pago no conservó la transacción exterior.',1;
    EXEC finanzas.PA_E5_PagoBeneficiario_Ins_Confirmado @json,@datos OUTPUT,@ok OUTPUT,@mensaje OUTPUT,@codigo OUTPUT,@http OUTPUT;
    IF ISNULL(@ok,0)<>1 OR @@TRANCOUNT<>1 THROW 51000,N'QA: falló el reintento.',1;
    IF (SELECT COUNT_BIG(1) FROM finanzas.PagoSocio P JOIN finanzas.PagoBeneficiarioE5 B ON B.pago_socio_id=P.pago_socio_id
        WHERE P.liquidacion_socio_id=@liq AND P.estado=1 AND P.estado_proceso='CONFIRMADO')<>1
       OR NOT EXISTS(SELECT 1 FROM finanzas.LiquidacionSocio L WHERE L.liquidacion_socio_id=@liq AND L.estado_proceso='PAGADA')
        THROW 51000,N'QA: pago o beneficiario inconsistente.',1;
    ROLLBACK TRANSACTION;
    SELECT N'OK: pago único, beneficiario, reintento y rollback.' resultado;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
