-- Definición vigente de prod.PA_GP_Tratamiento_Sel_Incidencia (origen V714__AP_prod.PA_GP_Tratamiento_Sel_Incidencia.sql).
IF OBJECT_ID(N'[prod].[PA_GP_Tratamiento_Sel_Incidencia]') IS NOT NULL
BEGIN
    DROP PROCEDURE [prod].[PA_GP_Tratamiento_Sel_Incidencia];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : prod.PA_GP_Tratamiento_Sel_Incidencia
' Descripción            : Consulta gp tratamiento para incidencia.
' Aplicativo / Módulo    : DESCO / prod
*******************************************************************************************************/
CREATE   PROCEDURE prod.PA_GP_Tratamiento_Sel_Incidencia
@Sesion UNIQUEIDENTIFIER,@Usuario BIGINT,@Uot BIGINT,@Actividad BIGINT
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF prod.FN_GP_Permiso(@Sesion,@Usuario,@Uot,'CULTIVOS_VER',0)<>1 THROW 51101,N'Acceso no autorizado.',1;
 IF NOT EXISTS(SELECT 1 FROM prod.GPActividad A JOIN prod.Parcela P ON P.parcela_id=A.parcela_id AND P.estado=1
  JOIN prod.PredioAmbito B ON B.predio_id=A.predio_id AND B.uot_id=@Uot AND B.estado=1 AND B.convenio_uot_organizacion_id IS NULL
  WHERE A.actividad_id=@Actividad AND A.uot_id=@Uot AND A.estado=1) THROW 51102,N'Actividad no disponible.',1;
 SELECT T.evento_id eventoId,T.incidencia_id incidenciaId,T.tratamiento_id tratamientoId,
   C.nombre tratamiento,CASE WHEN T.estado=0 OR E.estado=0 THEN 'ELIMINADO'
     WHEN T.fecha_fin_real IS NOT NULL THEN 'FINALIZADO' ELSE 'EN_CURSO' END estado,
   E.observacion descripcion,T.fecha_inicio fechaInicio,
   T.fecha_fin_prevista fechaFinPrevista,T.fecha_fin_real fechaFinReal,
   T.descripcion_cierre descripcionCierre,E.usuario_creacion_id usuarioId,
   seg.FN_Usuario_NombreCompleto(E.usuario_creacion_id) usuarioNombre,P.nombre producto,U.cantidad cantidadUtilizada,P.unidad_medida unidadUtilizada
 FROM prod.GPIncidenciaTratamiento T JOIN prod.GPIncidencia I ON I.incidencia_id=T.incidencia_id
 JOIN prod.GPTratamiento C ON C.tratamiento_id=T.tratamiento_id
 JOIN prod.GPEvento E ON E.evento_id=T.evento_id
 LEFT JOIN logistica.UsoProductoTecnico U ON U.tipo_origen='GP' AND U.registro_id=T.evento_id
 LEFT JOIN logistica.ProgramacionProducto PP ON PP.programacion_producto_id=U.programacion_producto_id
 LEFT JOIN logistica.Producto P ON P.producto_id=PP.producto_id
 WHERE I.actividad_id=@Actividad AND I.estado=1 ORDER BY T.evento_id DESC;
END;
GO
