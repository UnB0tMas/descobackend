-- Definición vigente de logistica.PA_ProgramacionProducto_Ins_Solicitar (origen V843__AP_logistica.PA_ProgramacionProducto_Ins_Solicitar.sql).
IF OBJECT_ID(N'[logistica].[PA_ProgramacionProducto_Ins_Solicitar]') IS NOT NULL
BEGIN
    DROP PROCEDURE [logistica].[PA_ProgramacionProducto_Ins_Solicitar];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : logistica.PA_ProgramacionProducto_Ins_Solicitar
' Descripción            : Registra programacion producto para solicitar.
' Aplicativo / Módulo    : DESCO / logistica
*******************************************************************************************************/
CREATE   PROCEDURE logistica.PA_ProgramacionProducto_Ins_Solicitar
 @nUsuarioId BIGINT,@nUotId BIGINT,@nAlmacenId BIGINT,@nProductoId BIGINT,@nEmpleadoId BIGINT,
 @nCantidad DECIMAL(19,3),@cActividad NVARCHAR(250),@cLugar NVARCHAR(300),
 @dInicio DATETIME2(0),@dFin DATETIME2(0)=NULL,@nArchivoId BIGINT=NULL,
 @cObservacion NVARCHAR(500)=NULL,@gClaveIdempotencia UNIQUEIDENTIFIER,
 @nProgramacionId BIGINT OUTPUT,@bResultado BIT OUTPUT,@cMensaje NVARCHAR(300) OUTPUT
AS
BEGIN
 SET NOCOUNT ON;SET XACT_ABORT ON;
 DECLARE @TransaccionPropia BIT=CASE WHEN @@TRANCOUNT=0 THEN 1 ELSE 0 END;
 SELECT @nProgramacionId=NULL,@bResultado=0,@cMensaje=N'No se pudo registrar la solicitud.';
 SET @cActividad=NULLIF(LTRIM(RTRIM(@cActividad)),N'');
 SET @cLugar=NULLIF(LTRIM(RTRIM(@cLugar)),N'');
 IF @nCantidad IS NULL OR @nCantidad<=0 OR @cActividad IS NULL OR @cLugar IS NULL OR @dInicio IS NULL
  OR (@dFin IS NOT NULL AND @dFin<@dInicio) OR @gClaveIdempotencia IS NULL
 BEGIN SET @cMensaje=N'Complete correctamente los datos de la solicitud.';RETURN;END;
 IF seg.FN_Usuario_TienePermisoUOT(@nUsuarioId,@nUotId,'RECURSOS_CREAR')=0
 BEGIN SET @cMensaje=N'No tiene permiso para solicitar recursos en esta UOT.';RETURN;END;
 IF NOT EXISTS(SELECT 1 FROM logistica.Almacen WHERE almacen_id=@nAlmacenId AND uot_propietaria_id=@nUotId AND estado=1)
 BEGIN SET @cMensaje=N'El almacén seleccionado no está disponible en esta UOT.';RETURN;END;
 IF NOT EXISTS(SELECT 1 FROM logistica.AlmacenUOT WHERE almacen_id=@nAlmacenId AND uot_id=@nUotId
 AND estado=1 AND fecha_hasta IS NULL AND permite_salida=1)
 BEGIN SET @cMensaje=N'El almacén no permite entregar recursos en esta UOT.';RETURN;END;
 IF NOT EXISTS(SELECT 1 FROM logistica.Producto P JOIN logistica.ProductoUOTPolitica U ON U.producto_id=P.producto_id AND U.uot_id=@nUotId
 WHERE P.producto_id=@nProductoId AND P.estado=1 AND U.estado=1 AND U.permite_uso_interno=1)
 BEGIN SET @cMensaje=N'El producto no está habilitado para uso interno en esta UOT.';RETURN;END;
 IF NOT EXISTS(SELECT 1 FROM org.Empleado E JOIN org.EmpleadoUOT EU ON EU.empleado_id=E.empleado_id
 WHERE E.empleado_id=@nEmpleadoId AND E.estado=1 AND (E.fecha_cese IS NULL OR E.fecha_cese>=CONVERT(DATE,SYSUTCDATETIME())) AND EU.uot_id=@nUotId AND EU.estado=1 AND EU.fecha_desde<=CONVERT(DATE,SYSUTCDATETIME())
   AND (EU.fecha_hasta IS NULL OR EU.fecha_hasta>=CONVERT(DATE,SYSUTCDATETIME())))
 BEGIN SET @cMensaje=N'El empleado no pertenece a esta UOT.';RETURN;END;
 IF @nArchivoId IS NOT NULL AND NOT EXISTS(SELECT 1 FROM archivo.Archivo WHERE archivo_id=@nArchivoId AND uot_id=@nUotId AND estado=1
  AND proveedor_almacenamiento='LOCAL' AND clave_almacenamiento IS NOT NULL)
 BEGIN SET @cMensaje=N'El documento de autorización no está disponible en esta UOT.';RETURN;END;
 BEGIN TRY
  IF @TransaccionPropia=1
  BEGIN
      SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
      BEGIN TRANSACTION;
  END;
  SELECT @nProgramacionId=programacion_producto_id FROM logistica.ProgramacionProducto WITH(UPDLOCK,HOLDLOCK) WHERE clave_idempotencia=@gClaveIdempotencia;
  IF @nProgramacionId IS NOT NULL
  BEGIN
   IF NOT EXISTS(SELECT 1 FROM logistica.ProgramacionProducto WHERE programacion_producto_id=@nProgramacionId AND uot_id=@nUotId AND almacen_id=@nAlmacenId AND producto_id=@nProductoId AND empleado_id=@nEmpleadoId AND cantidad_programada=@nCantidad AND actividad=@cActividad AND lugar_destino=@cLugar AND fecha_inicio=@dInicio AND (fecha_fin=@dFin OR (fecha_fin IS NULL AND @dFin IS NULL)) AND (observacion=@cObservacion OR (observacion IS NULL AND @cObservacion IS NULL)) AND (archivo_autorizacion_id=@nArchivoId OR (archivo_autorizacion_id IS NULL AND @nArchivoId IS NULL)) AND usuario_solicitante_id=@nUsuarioId)
      THROW 51001,N'CLAVE_REUTILIZADA',1;
   IF @TransaccionPropia=1 COMMIT TRANSACTION;
   SET @bResultado=1;SET @cMensaje=N'La solicitud ya fue registrada.';RETURN;
  END;
  IF @nArchivoId IS NOT NULL AND NOT EXISTS(
      SELECT 1 FROM archivo.Archivo A WITH (UPDLOCK,HOLDLOCK)
      WHERE A.archivo_id=@nArchivoId AND A.uot_id=@nUotId AND A.estado=1
        AND A.proveedor_almacenamiento='LOCAL' AND A.clave_almacenamiento IS NOT NULL
        AND (ISNULL(A.tipo_evidencia,'') NOT IN ('SUMINISTRO_MOVIMIENTO','PROGRAMACION_PRODUCTO')
             OR (A.tipo_evidencia='PROGRAMACION_PRODUCTO' AND A.usuario_id=@nUsuarioId AND A.categoria='DOCUMENTO'))
  )
  BEGIN SET @cMensaje=N'El documento de autorización no está disponible.';THROW 51121,@cMensaje,1;END;
  IF NOT EXISTS(SELECT 1 FROM logistica.AlmacenProductoStock WITH(UPDLOCK,HOLDLOCK)
   WHERE almacen_id=@nAlmacenId AND producto_id=@nProductoId AND estado=1)
  BEGIN SET @cMensaje=N'El producto debe estar incorporado y activo en el almacén seleccionado.';THROW 51121,@cMensaje,1;END;
  INSERT logistica.ProgramacionProducto(uot_id,almacen_id,producto_id,empleado_id,cantidad_programada,actividad,lugar_destino,fecha_inicio,fecha_fin,
   observacion,archivo_autorizacion_id,usuario_solicitante_id,clave_idempotencia)
  VALUES(@nUotId,@nAlmacenId,@nProductoId,@nEmpleadoId,@nCantidad,@cActividad,@cLugar,@dInicio,@dFin,@cObservacion,@nArchivoId,@nUsuarioId,@gClaveIdempotencia);
  SET @nProgramacionId=CONVERT(BIGINT,SCOPE_IDENTITY());
  IF @TransaccionPropia=1 COMMIT TRANSACTION;
   SET @bResultado=1;SET @cMensaje=N'Solicitud registrada correctamente.';
 END TRY BEGIN CATCH
  IF @TransaccionPropia=1 AND XACT_STATE()<>0 ROLLBACK TRANSACTION;
  SET @nProgramacionId=NULL;
  IF @TransaccionPropia=0 AND ERROR_NUMBER() NOT IN(51001,51121) THROW;
  SET @cMensaje=CASE WHEN ERROR_NUMBER()=51121 THEN ERROR_MESSAGE() WHEN ERROR_MESSAGE() LIKE '%CLAVE_REUTILIZADA%' THEN N'La solicitud ya fue utilizada para otra operación.'
  ELSE N'No se pudo registrar la solicitud.' END;
 END CATCH;
END;
GO
