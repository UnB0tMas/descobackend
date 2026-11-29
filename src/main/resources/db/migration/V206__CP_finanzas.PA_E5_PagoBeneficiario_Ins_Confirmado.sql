-- Definición vigente de finanzas.PA_E5_PagoBeneficiario_Ins_Confirmado (origen V880__AP_finanzas.PA_E5_PagoBeneficiario_Ins_Confirmado.sql).
IF OBJECT_ID(N'[finanzas].[PA_E5_PagoBeneficiario_Ins_Confirmado]') IS NOT NULL
BEGIN
    DROP PROCEDURE [finanzas].[PA_E5_PagoBeneficiario_Ins_Confirmado];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : finanzas.PA_E5_PagoBeneficiario_Ins_Confirmado
' Descripción            : Registra e5 pago beneficiario para confirmado.
' Aplicativo / Módulo    : DESCO / finanzas
*******************************************************************************************************/
CREATE   PROCEDURE finanzas.PA_E5_PagoBeneficiario_Ins_Confirmado
 @cJson NVARCHAR(MAX), @cDatos NVARCHAR(MAX) OUTPUT, @bResultado BIT OUTPUT,
 @cMensaje NVARCHAR(300) OUTPUT,@cCodigoRespuesta VARCHAR(60) OUTPUT,@nHttpRespuesta SMALLINT OUTPUT
AS
BEGIN
 SET NOCOUNT ON;SET XACT_ABORT ON;
 -- Solo confirmar o revertir la transacción que este PA inicia.
 DECLARE @tranEntrada INT=@@TRANCOUNT;
 SELECT @bResultado=0,@cDatos=NULL,@cMensaje=N'No fue posible registrar el pago.',@cCodigoRespuesta='E5_PAGO_ERROR',@nHttpRespuesta=400;
 IF ISJSON(@cJson)<>1 RETURN;
 DECLARE @liq BIGINT=TRY_CONVERT(BIGINT,JSON_VALUE(@cJson,'$.filtros.liquidacionId')),
   @beneficiario BIGINT=TRY_CONVERT(BIGINT,JSON_VALUE(@cJson,'$.datos.beneficiarioPersonaId')),
   @comprobante BIGINT=TRY_CONVERT(BIGINT,JSON_VALUE(@cJson,'$.datos.comprobanteArchivoId')),
   @motivo NVARCHAR(500)=NULLIF(TRIM(JSON_VALUE(@cJson,'$.datos.motivoEntrega')),N''),
   @titular BIGINT,@estadoCamp VARCHAR(30),@estadoLiquidacion VARCHAR(20),
   @medio VARCHAR(30)=UPPER(JSON_VALUE(@cJson,'$.datos.medioPago')),
   @referencia VARCHAR(100)=NULLIF(TRIM(JSON_VALUE(@cJson,'$.datos.referencia')),''),
   @uot BIGINT,@usuario BIGINT,@sesion BIGINT,@dispositivo BIGINT,@empleado BIGINT,@modulo INT,
   @corr UNIQUEIDENTIFIER,@sol UNIQUEIDENTIFIER,@ip VARCHAR(64),@endpoint NVARCHAR(250),@ok BIT,@msg NVARCHAR(300),
   @ret BIT,@respuesta NVARCHAR(MAX),@detalle NVARCHAR(300),@codigo VARCHAR(60),@http SMALLINT,
   @pagoId BIGINT;
 IF (@comprobante IS NULL AND JSON_VALUE(@cJson,'$.datos.comprobanteArchivoId') IS NOT NULL)
    OR (@comprobante IS NOT NULL AND @comprobante<1)
 BEGIN SET @cMensaje=N'Comprobante no válido.';RETURN;END;
 IF @medio IS NULL OR @medio NOT IN ('YAPE','PLIN','EFECTIVO','DEPOSITO') OR @beneficiario IS NULL
 BEGIN SET @cMensaje=N'Indique un beneficiario y un método de pago válido.';RETURN;END;
 IF @medio='YAPE' AND (@referencia IS NULL OR LEN(@referencia)<>3 OR @referencia LIKE '%[^0-9]%')
 BEGIN SET @cMensaje=N'Yape requiere los tres dígitos de verificación de la operación.';RETURN;END;
 IF @medio='DEPOSITO' AND @referencia IS NULL
 BEGIN SET @cMensaje=N'El depósito requiere un número de operación bancaria.';RETURN;END;
 IF @medio='PLIN' AND @referencia IS NOT NULL AND LEN(@referencia)>60
 BEGIN SET @cMensaje=N'La referencia de Plin contiene caracteres no permitidos.';RETURN;END;
 IF @medio='EFECTIVO' AND @referencia IS NOT NULL
 BEGIN SET @cMensaje=N'El pago en efectivo no debe llevar número de operación.';RETURN;END;
 SELECT @uot=C.uot_id,@titular=PE.persona_id,@estadoCamp=C.estado_proceso,@estadoLiquidacion=L.estado_proceso FROM finanzas.LiquidacionSocio L
 JOIN comercial.ParticipacionCampaniaSocio PC ON PC.participacion_campania_socio_id=L.participacion_campania_socio_id
 JOIN comercial.CampaniaVenta C ON C.campania_venta_id=PC.campania_venta_id AND C.estado=1
 JOIN org.SocioAsociacion SA ON SA.socio_asociacion_id=PC.socio_asociacion_id
 JOIN org.Persona PE ON PE.persona_id=SA.socio_id AND PE.estado=1
 WHERE L.liquidacion_socio_id=@liq AND L.estado=1;
 -- PAGADA solo permite que el procedimiento central resuelva un reintento idempotente.
 IF @estadoLiquidacion IS NOT NULL AND @estadoLiquidacion NOT IN ('APROBADA','PAGADA')
 BEGIN SET @cMensaje=N'La liquidación requiere aprobación.';SET @nHttpRespuesta=409;RETURN;END;
 IF @uot IS NULL OR @estadoCamp<>'ACTIVA' OR
    CONVERT(DATE,DATEADD(HOUR,-5,SYSUTCDATETIME())) NOT BETWEEN
    (SELECT fecha_inicio FROM comercial.CampaniaVenta WHERE campania_venta_id=
       (SELECT PC.campania_venta_id FROM finanzas.LiquidacionSocio L
        JOIN comercial.ParticipacionCampaniaSocio PC ON PC.participacion_campania_socio_id=L.participacion_campania_socio_id
        WHERE L.liquidacion_socio_id=@liq))
    AND (SELECT fecha_fin FROM comercial.CampaniaVenta WHERE campania_venta_id=
       (SELECT PC.campania_venta_id FROM finanzas.LiquidacionSocio L
        JOIN comercial.ParticipacionCampaniaSocio PC ON PC.participacion_campania_socio_id=L.participacion_campania_socio_id
        WHERE L.liquidacion_socio_id=@liq))
 BEGIN SET @cMensaje=N'Solo se pagan liquidaciones aprobadas de campañas vigentes.';RETURN;END;
 IF NOT EXISTS(SELECT 1 FROM org.Persona WHERE persona_id=@beneficiario AND estado=1)
 BEGIN SET @cMensaje=N'El receptor no existe o no está activo.';RETURN;END;
 IF @beneficiario<>@titular AND (@motivo IS NULL OR LEN(@motivo)<10)
 BEGIN SET @cMensaje=N'Detalle la autorización o motivo de entrega a una persona distinta del socio.';RETURN;END;
 BEGIN TRY
 EXEC seg.PA_Operacion_Sel_ContextoAutorizado @cJson=@cJson,@cCodigoPermiso='PAGOS_CONFIRMAR',
  @nUsuarioId=@usuario OUTPUT,@nSesionUsuarioId=@sesion OUTPUT,@nDispositivoUsuarioId=@dispositivo OUTPUT,
  @nEmpleadoId=@empleado OUTPUT,@nModuloId=@modulo OUTPUT,@gCorrelacionId=@corr OUTPUT,
  @gSolicitudId=@sol OUTPUT,@cIp=@ip OUTPUT,@cEndpoint=@endpoint OUTPUT,
  @bResultado=@ok OUTPUT,@cMensaje=@msg OUTPUT;
 IF ISNULL(@ok,0)<>1 OR seg.FN_Usuario_TienePermisoUOT(@usuario,@uot,'PAGOS_CONFIRMAR')<>1
  THROW 51720,N'No dispone de permiso para pagar a este socio.',1;
 IF @tranEntrada=0 BEGIN TRANSACTION;
 IF @comprobante IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM archivo.Archivo A WITH (UPDLOCK,HOLDLOCK)
    WHERE A.archivo_id=@comprobante AND A.uot_id=@uot AND A.usuario_id=@usuario
      AND A.estado=1 AND A.proveedor_almacenamiento='LOCAL' AND A.categoria='COMPROBANTE'
      AND A.mime_type IN ('application/pdf','image/jpeg','image/png','image/webp')
      AND A.tamano_bytes>0 AND A.tamano_bytes<=10485760
 ) THROW 51723,N'El comprobante no está disponible para este pago.',1;
 -- Un solo pago: se reutiliza la operación E5 idempotente y transaccional.
 EXEC finanzas.PA_APAPPSS_E5_Ejecutar @cAccion='PAGAR',@cJson=@cJson,
  @cDatos=@respuesta OUTPUT,@bResultado=@ret OUTPUT,@cMensaje=@detalle OUTPUT,
  @cCodigoRespuesta=@codigo OUTPUT,@nHttpRespuesta=@http OUTPUT;
 IF ISNULL(@ret,0)<>1
 BEGIN
    -- Las salidas funcionales tempranas no han escrito movimientos financieros.
    IF @tranEntrada=0 AND XACT_STATE()<>0 ROLLBACK TRANSACTION;
    SELECT @cMensaje=@detalle,@cCodigoRespuesta=@codigo,@nHttpRespuesta=@http,@cDatos=NULL;
    RETURN;
 END;
 SELECT @pagoId=P.pago_socio_id
 FROM OPENJSON(@respuesta,'$.pagos') WITH (pagoId BIGINT '$.pagoId') J
 JOIN finanzas.PagoSocio P WITH (UPDLOCK,HOLDLOCK) ON P.pago_socio_id=J.pagoId
 WHERE P.liquidacion_socio_id=@liq AND P.estado=1 AND P.estado_proceso='CONFIRMADO';
 IF @pagoId IS NULL THROW 51721,N'No se identificó el pago confirmado.',1;
 IF @comprobante IS NOT NULL AND EXISTS (
    SELECT 1 FROM finanzas.PagoBeneficiarioE5 B WITH (UPDLOCK,HOLDLOCK)
    WHERE B.comprobante_archivo_id=@comprobante AND B.pago_socio_id<>@pagoId
 ) THROW 51723,N'El comprobante no está disponible para este pago.',1;
 IF NOT EXISTS(SELECT 1 FROM finanzas.PagoBeneficiarioE5 WHERE pago_socio_id=@pagoId)
 BEGIN
  INSERT finanzas.PagoBeneficiarioE5(pago_socio_id,beneficiario_persona_id,documento,nombre,usuario_registro_id,motivo_entrega,comprobante_archivo_id)
  SELECT @pagoId,PE.persona_id,CONCAT(PE.tipo_documento,':',PE.numero_documento),
    CONCAT(PE.nombres,N' ',PE.apellido_paterno,N' ',COALESCE(PE.apellido_materno,N'')),@usuario,
    CASE WHEN @beneficiario<>@titular THEN @motivo ELSE NULL END,@comprobante
  FROM org.Persona PE WHERE PE.persona_id=@beneficiario AND PE.estado=1;
  IF @@ROWCOUNT<>1 THROW 51722,N'El beneficiario ya no está activo.',1;
 END
 ELSE IF ISNULL((SELECT comprobante_archivo_id FROM finanzas.PagoBeneficiarioE5 WHERE pago_socio_id=@pagoId),0)
         <>ISNULL(@comprobante,0)
     THROW 51724,N'El comprobante de un pago confirmado no puede cambiarse.',1;
 IF @tranEntrada=0 COMMIT TRANSACTION;
 SELECT @cDatos=@respuesta,@bResultado=1,@cMensaje=N'Pago realizado y beneficiario auditado.',
  @cCodigoRespuesta='E5_PAGO_OK',@nHttpRespuesta=200;
 END TRY BEGIN CATCH
    DECLARE @errorPago INT=ERROR_NUMBER(),@origenPago NVARCHAR(257)=ERROR_PROCEDURE(),
            @lineaPago INT=ERROR_LINE(),@mensajeSql NVARCHAR(4000)=ERROR_MESSAGE();
    SELECT @bResultado=0,@cDatos=NULL;
    -- Si un llamador externo inició la transacción, debe recibir el error original.
    IF @tranEntrada>0
        THROW;
    IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
    -- Conservar el diagnóstico real fuera de la transacción que se acaba de revertir.
    BEGIN TRY
        INSERT auditoria.ErrorBaseDatos(fecha_utc,numero_error,procedimiento,linea,codigo,correlacion_id,mensaje_sql)
        VALUES(SYSUTCDATETIME(),@errorPago,@origenPago,@lineaPago,CONCAT('E5_PAGO_',@errorPago),@corr,@mensajeSql);
    END TRY
    BEGIN CATCH
        SET @bResultado=0;
    END CATCH;
    -- Los errores técnicos se propagan al PaTrace de Java; no se presentan como conflictos de negocio.
    IF @errorPago NOT BETWEEN 51600 AND 51699
       AND @errorPago NOT IN (51038,51501,51502,51503,51508,51702,51720,51722,51723,51724,
                             51744,51812,51813,51814,51817,51840,51841,51842,51843)
        THROW;
    SELECT @cCodigoRespuesta=CONCAT('E5_PAGO_',@errorPago),
           @nHttpRespuesta=CASE WHEN @errorPago IN (51600,51601,51636,51720) THEN 403 ELSE 409 END,
           @cMensaje=CASE @errorPago
             WHEN 51744 THEN N'Fondos insuficientes. Confirme los cobros del comprador antes de pagar.'
             WHEN 51038 THEN N'Ya existe una liquidación vigente para este socio.'
             WHEN 51501 THEN N'El pago supera el saldo autorizado.'
             WHEN 51502 THEN N'La campaña está cerrada y no admite pagos.'
             WHEN 51503 THEN N'La campaña está cerrada y no admite cambios.'
             WHEN 51508 THEN N'La liquidación aprobada no puede modificarse.'
             WHEN 51702 THEN N'La liquidación aprobada no puede modificarse.'
             WHEN 51720 THEN N'No tiene permiso para registrar este pago.'
             WHEN 51722 THEN N'El receptor ya no está activo.'
             WHEN 51723 THEN N'El comprobante no está disponible para este pago.'
             WHEN 51724 THEN N'El comprobante de un pago confirmado no puede cambiarse.'
             WHEN 51812 THEN N'Apruebe los gastos pendientes antes de pagar.'
             WHEN 51813 THEN N'La liquidación ya no coincide con los datos confirmados. Solicite su revisión.'
             WHEN 51814 THEN N'El socio ya tiene un pago confirmado.'
             WHEN 51817 THEN N'Identifique a la persona que recibe el pago.'
             WHEN 51840 THEN N'El pago confirmado no puede modificarse.'
             WHEN 51841 THEN N'La campaña no está vigente para registrar pagos.'
             WHEN 51842 THEN N'El pago debe cancelar íntegramente la liquidación una sola vez.'
             WHEN 51843 THEN N'La liquidación pagada no puede modificarse.'
             ELSE LEFT(@mensajeSql,300) END;
 END CATCH;
END;
GO
