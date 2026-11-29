-- Definición vigente de finanzas.PA_GastoCampania_Upd_Aprobar (origen V892__AP_finanzas.PA_GastoCampania_Upd_Aprobar.sql).
IF OBJECT_ID(N'[finanzas].[PA_GastoCampania_Upd_Aprobar]') IS NOT NULL
BEGIN
    DROP PROCEDURE [finanzas].[PA_GastoCampania_Upd_Aprobar];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : finanzas.PA_GastoCampania_Upd_Aprobar
' Descripción            : Gestiona gasto campania: aprobar.
' Aplicativo / Módulo    : DESCO / finanzas
*******************************************************************************************************/
CREATE   PROCEDURE [finanzas].[PA_GastoCampania_Upd_Aprobar](@cJson NVARCHAR(MAX),@bResultado BIT OUTPUT,@cMensaje NVARCHAR(300) OUTPUT,
    @cCodigoRespuesta VARCHAR(60)=NULL OUTPUT,
    @nHttpRespuesta SMALLINT=NULL OUTPUT
)
AS BEGIN
    SET @cMensaje=NULL; SET @cCodigoRespuesta=NULL; SET @nHttpRespuesta=NULL;

    /* Respuesta explícita; mensajes públicos aprobados. */
    SET NOCOUNT ON;
    DECLARE @__DbTranEntrada INT = @@TRANCOUNT,
            @__DbTranAbierta BIT = 0,
            @__DbSavepoint VARCHAR(32) = REPLACE(CONVERT(VARCHAR(36),NEWID()),'-',''),
            @__DbMensaje NVARCHAR(300),
            @__DbError BIT = 0;
    SET @bResultado = 0;
    SET ANSI_NULLS ON;
    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET ARITHABORT ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET NUMERIC_ROUNDABORT OFF;

    BEGIN TRY
  SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @nUsuario BIGINT,@nSesion BIGINT,@nDisp BIGINT,@nEmp BIGINT,@nModulo INT,@gCorr UNIQUEIDENTIFIER,@gSol UNIQUEIDENTIFIER,@cIp VARCHAR(64),@cEnd NVARCHAR(250),@nOp BIGINT,@bRep BIT,@cEstadoOp VARCHAR(20),@cIdRes NVARCHAR(200),@cCodRes VARCHAR(40),@bIni BIT,@cMsg NVARCHAR(300),@bFin BIT,@cMsgFin NVARCHAR(300),@nAud BIGINT,@nTrans BIGINT,@nId BIGINT,@nImporte DECIMAL(19,4),@nProrr DECIMAL(19,4),@cIdent NVARCHAR(200);
SELECT @bResultado=0,@cMensaje=N'No se pudo aprobar el gasto.';
EXEC seg.PA_Operacion_Ins_IniciarIdempotente @cJson=@cJson,@cCodigoPermiso='GASTOS_APROBAR',@cAmbito='GASTO_APROBAR',@nUsuarioId=@nUsuario OUTPUT,@nSesionUsuarioId=@nSesion OUTPUT,@nDispositivoUsuarioId=@nDisp OUTPUT,@nEmpleadoId=@nEmp OUTPUT,@nModuloId=@nModulo OUTPUT,@gCorrelacionId=@gCorr OUTPUT,@gSolicitudId=@gSol OUTPUT,@cIp=@cIp OUTPUT,@cEndpoint=@cEnd OUTPUT,@nOperacionIdempotenteId=@nOp OUTPUT,@bEsRepetida=@bRep OUTPUT,@cEstadoOperacion=@cEstadoOp OUTPUT,@cIdentificadorResultado=@cIdRes OUTPUT,@cCodigoResultado=@cCodRes OUTPUT,@bResultado=@bIni OUTPUT,@cMensaje=@cMsg OUTPUT;
IF @bIni=0 AND @bRep=0 BEGIN SET @cMensaje=@cMsg;
GOTO __DESCO_Salida;
END;
IF @bRep=1 BEGIN SET @bResultado=CASE WHEN @cEstadoOp='COMPLETADA' THEN 1 ELSE 0 END;
SET @cMensaje=CASE WHEN @cEstadoOp='COMPLETADA' THEN N'La solicitud ya fue procesada correctamente.' ELSE N'La solicitud ya se encuentra en proceso.' END;
GOTO __DESCO_Salida;
END;
 SELECT @nId=gastoCampaniaId FROM OPENJSON(@cJson,'$.gasto') WITH(gastoCampaniaId BIGINT '$.gastoCampaniaId');
SELECT @nImporte=importe FROM finanzas.GastoCampania WHERE gasto_campania_id=@nId AND estado=1 AND estado_proceso='REGISTRADO';
SELECT @nProrr=COALESCE(SUM(importe_asignado),0) FROM finanzas.GastoProrrateoSocio WHERE gasto_campania_id=@nId AND estado=1;
IF @nImporte IS NULL BEGIN SET @cMensaje=N'El gasto seleccionado no está disponible para aprobación.';
GOTO Fallar;
END;
IF ABS(@nImporte-@nProrr)>0.01 BEGIN SET @cMensaje=N'Complete correctamente el prorrateo antes de aprobar el gasto.';
GOTO Fallar;
END;
DECLARE @__E5Lock INT,@__E5Camp BIGINT;
SELECT @__E5Camp=(SELECT campania_venta_id FROM finanzas.GastoCampania WHERE gasto_campania_id=@nId);
IF EXISTS (SELECT 1 FROM finanzas.PagoSocio PG
 JOIN finanzas.LiquidacionSocio L ON L.liquidacion_socio_id=PG.liquidacion_socio_id
 JOIN comercial.ParticipacionCampaniaSocio PS ON PS.participacion_campania_socio_id=L.participacion_campania_socio_id
 WHERE PS.campania_venta_id=@__E5Camp AND PG.estado=1 AND PG.estado_proceso IN('CONFIRMADO','ANULADO'))
 THROW 51810,N'No se admiten cambios de gastos porque ya se realizó un pago a socios.',1;
BEGIN TRY BEGIN
    IF @__DbTranEntrada = 0 BEGIN TRANSACTION;
    ELSE SAVE TRANSACTION @__DbSavepoint;
    SET @__DbTranAbierta = 1;
END;
DECLARE @__E5LockResource NVARCHAR(255)=CONCAT('APAPPSS_E5_CAMP_',@__E5Camp);
EXEC @__E5Lock=sys.sp_getapplock @Resource=@__E5LockResource,
 @LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
IF @__E5Lock<0 THROW 51811,N'La campaña está siendo procesada.',1;
IF EXISTS (SELECT 1 FROM finanzas.PagoSocio PG
 JOIN finanzas.LiquidacionSocio L ON L.liquidacion_socio_id=PG.liquidacion_socio_id
 JOIN comercial.ParticipacionCampaniaSocio PS ON PS.participacion_campania_socio_id=L.participacion_campania_socio_id
 WHERE PS.campania_venta_id=@__E5Camp AND PG.estado=1 AND PG.estado_proceso IN('CONFIRMADO','ANULADO'))
 THROW 51810,N'No se admiten cambios de gastos porque ya se realizó un pago a socios.',1;

-- El total y la capacidad se verifican nuevamente bajo el bloqueo de campaña.
SELECT @nImporte=G.importe FROM finanzas.GastoCampania G WITH (UPDLOCK,HOLDLOCK)
WHERE G.gasto_campania_id=@nId AND G.estado=1 AND G.estado_proceso='REGISTRADO';
IF @@ROWCOUNT<>1 THROW 51615,N'El gasto cambió. Actualice el detalle.',1;
SELECT @nProrr=COALESCE(SUM(GP.importe_asignado),0)
FROM finanzas.GastoProrrateoSocio GP WITH (UPDLOCK,HOLDLOCK)
WHERE GP.gasto_campania_id=@nId AND GP.estado=1;
IF @nImporte<>@nProrr THROW 51615,N'La suma de las cuotas debe coincidir con el gasto.',1;
IF EXISTS (
    SELECT 1 FROM finanzas.GastoProrrateoSocio GP
    LEFT JOIN finanzas.V_E5_CapacidadGastoSocio V ON V.participacionId=GP.participacion_campania_socio_id AND V.campaniaId=@__E5Camp
    WHERE GP.gasto_campania_id=@nId AND GP.estado=1 AND GP.importe_asignado>0
      AND (V.participacionId IS NULL OR V.kilos<=0 OR V.ventaEfectiva<=0 OR ROUND(V.capacidad-GP.importe_asignado,2)<0)
) THROW 51629,N'Hay cuotas sin venta confirmada o que superan el saldo del socio. Revise el reparto.',1;
UPDATE finanzas.GastoCampania SET estado_proceso='APROBADO' WHERE gasto_campania_id=@nId;
SET @cIdent=CONVERT(NVARCHAR(200),@nId);
EXEC auditoria.PA_Operacion_Ins_RegistrarCambio @nUsuario,@nSesion,@nDisp,@nModulo,'APROBAR','finanzas','GastoCampania',@cIdent,NULL,NULL,NULL,'estado_proceso','REGISTRADO','APROBADO',@cIp,@gCorr,@gSol,@cEnd,@nAud OUTPUT,@nTrans OUTPUT;
/* Confirmar datos e idempotencia juntos. */EXEC auditoria.PA_OperacionIdempotente_Upd_Finalizar @nOperacionIdempotenteId=@nOp,@cEstadoOperacion='COMPLETADA',@cEsquemaEntidad='finanzas',@cNombreEntidad='GastoCampania',@cIdentificadorResultado=@cIdent,@cCodigoResultado='GASTO_APROBADO',@bResultado=@bFin OUTPUT,@cMensaje=@cMsgFin OUTPUT;
IF ISNULL(@bFin,0) = 0
    THROW 51003, N'DESCO_IDEMPOTENCIA_NO_CERRADA', 1;
BEGIN
    IF @__DbTranAbierta = 1
    BEGIN
        IF @__DbTranEntrada = 0 COMMIT TRANSACTION;
        SET @__DbTranAbierta = 0;
    END;
END;
SET @bResultado=1;
SET @cMensaje=N'Gasto aprobado correctamente.';
GOTO __DESCO_Salida;
 END TRY BEGIN CATCH
SET @bResultado = 0;
 IF XACT_STATE()<>0 BEGIN
    IF @__DbTranAbierta = 1
    BEGIN
        IF @__DbTranEntrada = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        ELSE IF @__DbTranEntrada > 0 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION @__DbSavepoint;
        SET @__DbTranAbierta = 0;
    END;
END;
SET @cMensaje=N'No se pudo aprobar el gasto. Intente nuevamente.';
IF ISNULL(@bResultado,0) = 0
BEGIN
EXEC [config].[PA_Respuesta_ResolverError]
    @cProcedimiento = N'finanzas.PA_GastoCampania_Upd_Aprobar',
    @cMensaje = @cMensaje OUTPUT,
    @cJson = @cJson,
    @bMensajePublicoGenerico = 0;
END;
END CATCH;
Fallar: IF @nOp IS NOT NULL AND @bResultado=0 EXEC auditoria.PA_OperacionIdempotente_Upd_Finalizar @nOperacionIdempotenteId=@nOp,@cEstadoOperacion='FALLIDA',@cEsquemaEntidad=NULL,@cNombreEntidad=NULL,@cIdentificadorResultado=NULL,@cCodigoResultado='NO_PROCESADO',@bResultado=@bFin OUTPUT,@cMensaje=@cMsgFin OUTPUT;
 
    END TRY
    BEGIN CATCH

        SET @__DbError = 1;
BEGIN
    IF @__DbTranAbierta = 1
    BEGIN
        IF @__DbTranEntrada = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        ELSE IF @__DbTranEntrada > 0 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION @__DbSavepoint;
        SET @__DbTranAbierta = 0;
    END;
END;
SET @bResultado = 0;
EXEC [config].[PA_Respuesta_ResolverError]
    @cProcedimiento = N'finanzas.PA_GastoCampania_Upd_Aprobar',
    @cMensaje = @cMensaje OUTPUT,
    @cJson = @cJson,
    @bMensajePublicoGenerico = 0;
    END CATCH;

__DESCO_Salida:
BEGIN TRY

IF @__DbTranAbierta = 1
BEGIN
BEGIN
    IF @__DbTranAbierta = 1
    BEGIN
        IF @__DbTranEntrada = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        ELSE IF @__DbTranEntrada > 0 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION @__DbSavepoint;
        SET @__DbTranAbierta = 0;
    END;
END;
IF ISNULL(@bResultado,0) = 1 OR NULLIF(@cMensaje,N'') IS NULL SET @cMensaje = N'La operación no se completó y sus cambios fueron revertidos.';
SET @bResultado = 0;
END;

    IF @bResultado = 0 AND @nOp IS NOT NULL AND XACT_STATE() <> -1
    BEGIN
        IF ISNULL(@bRep,0) = 0
        BEGIN
        BEGIN TRY
            EXEC [auditoria].[PA_OperacionIdempotente_Upd_MensajeFallido]
                 @nOperacionIdempotenteId = @nOp, @cMensajeResultado = @cMensaje;
        END TRY
        BEGIN CATCH
            -- No sustituir el motivo funcional por un fallo de registro secundario.
EXEC [config].[PA_Respuesta_ResolverError]
    @cProcedimiento = N'finanzas.PA_GastoCampania_Upd_Aprobar',
    @cMensaje = @__DbMensaje OUTPUT,
    @cJson = @cJson,
    @bMensajePublicoGenerico = 0;
        END CATCH;
        END
        ELSE
        BEGIN
            SELECT @cMensaje = COALESCE(mensaje_resultado,
                CASE WHEN estado_operacion = 'FALLIDA'
                     THEN N'La solicitud anterior no se completó. Corrija los datos y envíe una nueva solicitud.'
                     ELSE N'La solicitud todavía se está procesando. Consulte el resultado antes de repetirla.' END)
            FROM [auditoria].[OperacionIdempotente]
            WHERE operacion_idempotente_id = @nOp;
        END;
    END;

END TRY
BEGIN CATCH

        SET @__DbError = 1;
BEGIN
    IF @__DbTranAbierta = 1
    BEGIN
        IF @__DbTranEntrada = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        ELSE IF @__DbTranEntrada > 0 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION @__DbSavepoint;
        SET @__DbTranAbierta = 0;
    END;
END;
SET @bResultado = 0;
EXEC [config].[PA_Respuesta_ResolverError]
    @cProcedimiento = N'finanzas.PA_GastoCampania_Upd_Aprobar',
    @cMensaje = @cMensaje OUTPUT,
    @cJson = @cJson,
    @bMensajePublicoGenerico = 0;
END CATCH;
IF XACT_STATE() = -1 AND ISNULL(@bResultado,0) = 1
BEGIN
SET @bResultado = 0;
SET @cMensaje = N'La transacción no puede confirmarse. Vuelva a iniciar la solicitud.';
END;
SET @bResultado=ISNULL(@bResultado,0);
SELECT @cMensaje=R.mensaje,@cCodigoRespuesta=R.codigo,@nHttpRespuesta=R.http_sugerido
FROM config.FN_RespuestaUsuario(N'finanzas.PA_GastoCampania_Upd_Aprobar',@bResultado,@cMensaje) R;
IF @bResultado=1 RETURN 0;
RETURN 1;
END;
GO
