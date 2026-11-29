-- Definición vigente de logistica.PA_SuministroUOT_Sel_Kardex (origen V860__AP_logistica.PA_SuministroUOT_Sel_Kardex.sql).
IF OBJECT_ID(N'[logistica].[PA_SuministroUOT_Sel_Kardex]') IS NOT NULL
BEGIN
    DROP PROCEDURE [logistica].[PA_SuministroUOT_Sel_Kardex];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : logistica.PA_SuministroUOT_Sel_Kardex
' Descripción            : Consulta el kardex de suministro por UOT.
' Aplicativo / Módulo    : DESCO / Logística
*******************************************************************************************************/
CREATE PROCEDURE logistica.PA_SuministroUOT_Sel_Kardex
 @nUsuarioId BIGINT,@nSesionUsuarioId BIGINT,@nUotId BIGINT=NULL,@nSuministroId BIGINT=NULL,
 @bResultado BIT OUTPUT,@cMensaje NVARCHAR(300) OUTPUT,@cCodigoRespuesta VARCHAR(60)=NULL OUTPUT,@nHttpRespuesta SMALLINT=NULL OUTPUT
AS
BEGIN
 SET NOCOUNT ON; SELECT @bResultado=0,@cMensaje=N'No se pudo consultar el Kardex.',@cCodigoRespuesta='KARDEX_NO_DISPONIBLE',@nHttpRespuesta=400;
 DECLARE @Uot BIGINT=@nUotId,@General BIT,@Ok BIT,@Msg NVARCHAR(300); EXEC seg.PA_UOT_Sel_ResolverContextoSesion @nUsuarioId,@nSesionUsuarioId,@Uot,'INVENTARIO_VER',0,@Uot OUTPUT,@General OUTPUT,@Ok OUTPUT,@Msg OUTPUT;
 IF @Ok=0 BEGIN SET @cMensaje=@Msg; RETURN 1; END;
 ;WITH K AS(
  SELECT M.suministro_movimiento_id,M.suministro_id,M.uot_id,M.recurso_programado_id,M.recurso_movimiento_id,
         M.tipo_movimiento,M.cantidad,M.fecha_hora,M.documento_referencia,M.observacion,M.usuario_id,M.estado,M.archivo_sustento_id,M.motivo_salida,
         SUM(CONVERT(DECIMAL(19,3),CASE WHEN M.estado=1 THEN CASE WHEN M.tipo_movimiento IN('ENTRADA','DEVOLUCION','AJUSTE_ENTRADA','TRANSFERENCIA_ENTRADA') THEN M.cantidad ELSE -M.cantidad END ELSE 0 END))
   OVER(PARTITION BY M.suministro_id ORDER BY M.fecha_hora,M.suministro_movimiento_id ROWS UNBOUNDED PRECEDING) saldo
  FROM logistica.SuministroMovimiento M
 )
 SELECT K.suministro_movimiento_id suministroMovimientoId,K.suministro_id suministroId,K.uot_id uotId,U.codigo uotCodigo,U.nombre uotNombre,
        S.codigo,S.nombre,S.unidad_medida unidadMedida,K.recurso_programado_id recursoProgramadoId,K.tipo_movimiento tipoMovimiento,K.cantidad,K.fecha_hora fechaHora,
        K.documento_referencia documentoReferencia,K.archivo_sustento_id archivoSustentoId,
        A.nombre_original archivoSustentoNombre,K.motivo_salida motivoSalida,CASE WHEN SR.solicitud_recurso_id IS NOT NULL THEN CONCAT(COALESCE(K.observacion,N''), CASE WHEN SR.observacion_entrega IS NOT NULL THEN CONCAT(N' | Entrega: ',SR.observacion_entrega) ELSE N'' END, CASE WHEN SR.observacion_recepcion IS NOT NULL THEN CONCAT(N' | Recojo: ',SR.observacion_recepcion) ELSE N'' END) ELSE K.observacion END AS observacion,seg.FN_Usuario_NombreCompleto(US.usuario_id) usuario,K.saldo
 FROM K JOIN logistica.Suministro S ON S.suministro_id=K.suministro_id JOIN org.UOT U ON U.uot_id=K.uot_id LEFT JOIN seg.Usuario US ON US.usuario_id=K.usuario_id
 LEFT JOIN logistica.RecursoMovimiento RM ON RM.recurso_movimiento_id=K.recurso_movimiento_id AND RM.tipo_movimiento='ENTREGA'
 LEFT JOIN campo.SalidaRecursoE2 SR ON SR.recurso_programado_id=K.recurso_programado_id AND SR.suministro_id=K.suministro_id AND RM.recurso_movimiento_id IS NOT NULL AND K.tipo_movimiento='SALIDA'
 LEFT JOIN archivo.Archivo A ON A.archivo_id=K.archivo_sustento_id AND A.estado=1 AND A.uot_id=K.uot_id
 WHERE K.estado=1 AND (@nSuministroId IS NULL OR K.suministro_id=@nSuministroId)
   AND ((@General=0 AND K.uot_id=@Uot) OR (@General=1 AND (@Uot IS NULL OR K.uot_id=@Uot) AND seg.FN_Usuario_TienePermisoUOT(@nUsuarioId,K.uot_id,'INVENTARIO_VER')=1))
 ORDER BY K.fecha_hora DESC,K.suministro_movimiento_id DESC;
 SELECT @bResultado=1,@cMensaje=N'Kardex consultado.',@cCodigoRespuesta='KARDEX_CONSULTADO',@nHttpRespuesta=200; RETURN 0;
END;
GO
