-- Definición vigente de org.PA_Area_Sel_ListadoUOT (origen V296__CP_org.PA_Area_Sel_ListadoUOT.sql).
IF OBJECT_ID(N'[org].[PA_Area_Sel_ListadoUOT]') IS NOT NULL
BEGIN
    DROP PROCEDURE [org].[PA_Area_Sel_ListadoUOT];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : org.PA_Area_Sel_ListadoUOT
' Descripción            : Lista por UOT áreas de la organización.
' Aplicativo / Módulo    : DESCO / Organización
*******************************************************************************************************/
CREATE PROCEDURE [org].[PA_Area_Sel_ListadoUOT]
    @nUsuarioId BIGINT,@nUotId BIGINT,@bResultado BIT OUTPUT,@cMensaje NVARCHAR(300) OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET @bResultado=0; SET @cMensaje=N'No se pudieron consultar las áreas.';
    IF seg.FN_Usuario_TienePermisoUOT(@nUsuarioId,@nUotId,'ORGANIZACIONES_LISTAR')=0 BEGIN SET @cMensaje=N'No tiene permiso para consultar esta UOT.'; RETURN 1; END;
    SELECT A.area_id areaId,A.uot_id uotId,U.codigo uotCodigo,U.nombre uotNombre,A.area_padre_id areaPadreId,P.nombre areaPadre,A.codigo,A.nombre,A.estado FROM org.Area A JOIN org.UOT U ON U.uot_id=A.uot_id LEFT JOIN org.Area P ON P.area_id=A.area_padre_id AND P.uot_id=A.uot_id WHERE A.uot_id=@nUotId AND A.estado=1 ORDER BY A.nombre,A.area_id;
    SET @bResultado=1; SET @cMensaje=N'Áreas consultadas.'; RETURN 0;
END;
GO
