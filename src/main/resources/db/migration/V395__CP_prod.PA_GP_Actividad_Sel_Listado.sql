-- Definición vigente de prod.PA_GP_Actividad_Sel_Listado (origen V655__AP_prod.PA_GP_Actividad_Sel_Listado.sql).
IF OBJECT_ID(N'[prod].[PA_GP_Actividad_Sel_Listado]') IS NOT NULL
BEGIN
    DROP PROCEDURE [prod].[PA_GP_Actividad_Sel_Listado];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : prod.PA_GP_Actividad_Sel_Listado
' Descripción            : Consulta información de GP Actividad (listado).
' Aplicativo / Módulo    : DESCO / prod
*******************************************************************************************************/
CREATE PROCEDURE prod.PA_GP_Actividad_Sel_Listado
 @Sesion UNIQUEIDENTIFIER,@Usuario BIGINT,@Uot BIGINT,@Parcela BIGINT
AS
BEGIN
 SET NOCOUNT ON;
 IF prod.FN_GP_Permiso(@Sesion,@Usuario,@Uot,'CULTIVOS_VER',0)<>1
  THROW 51101,N'Acceso no autorizado.',1;
 IF NOT EXISTS(SELECT 1 FROM prod.Parcela P JOIN prod.PredioAmbito B ON B.predio_id=P.predio_id
  AND B.uot_id=@Uot AND B.estado=1 AND B.convenio_uot_organizacion_id IS NULL
  WHERE P.parcela_id=@Parcela)
  THROW 51102,N'Parcela fuera del ámbito general.',1;
 SELECT A.actividad_id AS actividadId,A.parcela_id AS parcelaId,A.predio_id AS predioId,
  A.rubro,A.cultivo_id AS cultivoId,A.especie_pecuaria_id AS especieId,
  A.variedad_cultivo_id AS variedadId,VC.nombre AS variedadNombre,
  COALESCE(A.nombre COLLATE DATABASE_DEFAULT,C.nombre COLLATE DATABASE_DEFAULT,E.nombre COLLATE DATABASE_DEFAULT) AS nombre,
  A.fecha_inicio AS fechaInicio,A.estado,A.estado_proceso AS estadoProceso,
  CASE WHEN A.rubro='CRIANZA' THEN COALESCE(X.cantidad_aproximada,X.cantidad) ELSE NULL END AS cantidadAproximada,
  CASE WHEN A.rubro='CRIANZA' THEN X.cantidad_exacta ELSE NULL END AS cantidadExacta,
  X.superficie_aproximada_m2 AS superficieAproximadaM2,
  X.superficie_exacta_m2 AS superficieExactaM2,
  X.censo_id AS versionActualId,X.fecha AS fechaUltimoCenso,
  CASE WHEN A.rubro='CULTIVO' THEN A.tipo_riego ELSE NULL END AS tipoRiego,
  CASE WHEN A.rubro='CULTIVO' THEN A.fuente_agua ELSE NULL END AS fuenteAgua
 FROM prod.GPActividad A
 LEFT JOIN prod.Cultivo C ON C.cultivo_id=A.cultivo_id
 LEFT JOIN prod.VariedadCultivo VC ON VC.variedad_cultivo_id=A.variedad_cultivo_id
 LEFT JOIN prod.EspeciePecuaria E ON E.especie_pecuaria_id=A.especie_pecuaria_id
 OUTER APPLY(SELECT TOP(1) N.cantidad_aproximada,N.cantidad_exacta,N.cantidad,
     N.superficie_aproximada_m2,N.superficie_exacta_m2,N.censo_id,N.fecha
   FROM prod.GPCenso N WHERE N.actividad_id=A.actividad_id
   ORDER BY N.fecha_registro DESC,N.censo_id DESC) X
 WHERE A.parcela_id=@Parcela AND A.uot_id=@Uot AND A.estado=1
 ORDER BY A.estado DESC,A.actividad_id DESC;
END;
GO
