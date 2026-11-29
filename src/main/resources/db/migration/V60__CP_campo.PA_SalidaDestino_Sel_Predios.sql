-- Definición vigente de campo.PA_SalidaDestino_Sel_Predios (origen V858__AP_campo.PA_SalidaDestino_Sel_Predios.sql).
IF OBJECT_ID(N'[campo].[PA_SalidaDestino_Sel_Predios]') IS NOT NULL
BEGIN
    DROP PROCEDURE [campo].[PA_SalidaDestino_Sel_Predios];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Control de actuaciones productivas por sesión, UOT y predio.
CREATE   PROCEDURE campo.PA_SalidaDestino_Sel_Predios
 @nUsuarioId BIGINT,@nUotId BIGINT,@cBuscar NVARCHAR(150)=NULL, @nSalidaId BIGINT=NULL, @nPredioId BIGINT=NULL
AS
BEGIN
 SET NOCOUNT ON;
 IF seg.FN_Usuario_TienePermisoUOT(@nUsuarioId,@nUotId,'SALIDAS_VER')<>1
   THROW 51341,N'No tiene permiso para consultar predios de la UOT.',1;
 IF @nSalidaId IS NOT NULL AND (seg.FN_Usuario_TienePermisoUOT(@nUsuarioId,@nUotId,'SALIDAS_EDITAR')<>1 OR NOT EXISTS (
     SELECT 1 FROM campo.SalidaE2 E
     JOIN seg.Usuario U ON U.usuario_id=@nUsuarioId AND U.persona_id=E.solicitante_empleado_id
         AND U.estado=1 AND U.estado_cuenta='ACTIVA'
     WHERE E.salida_campo_id=@nSalidaId AND E.uot_id=@nUotId AND E.convenio_id IS NULL
         AND E.estado IN ('APROBADA','EN_EJECUCION')))
   THROW 51341,N'No tiene autorización para incorporar predios a esta salida.',1;
 SELECT P.predio_id predioId, P.codigo,
    CASE WHEN G.posicion IS NULL THEN NULL ELSE G.posicion.Lat END latitud,
    CASE WHEN G.posicion IS NULL THEN NULL ELSE G.posicion.Long END longitud,
    CONCAT(P.nombre, CASE WHEN T.productor IS NULL THEN N'' ELSE N' · ' + T.productor END,
        CASE WHEN L.parcelas IS NULL THEN N'' ELSE N' · ' + L.parcelas END) nombre
 FROM prod.Predio P WITH (NOLOCK)
 LEFT JOIN geo.Ubicacion G WITH (NOLOCK) ON G.ubicacion_id=P.ubicacion_id
 OUTER APPLY (
     SELECT TOP (1) CONCAT(PE.nombres, N' ', PE.apellido_paterno, N' ', COALESCE(PE.apellido_materno,N'')) productor
     FROM prod.PredioTitularidad PT WITH (NOLOCK)
     JOIN org.Persona PE WITH (NOLOCK) ON PE.persona_id = PT.persona_id AND PE.estado = 1
     WHERE PT.predio_id = P.predio_id AND PT.estado = 1 AND PT.fecha_hasta IS NULL
     ORDER BY CASE WHEN PT.rol_titularidad='PRINCIPAL' THEN 0 ELSE 1 END,PT.persona_id
 ) T
 OUTER APPLY (
     SELECT STRING_AGG(CONVERT(NVARCHAR(MAX), PA.nombre), N', ') WITHIN GROUP (ORDER BY PA.parcela_id) parcelas
     FROM prod.Parcela PA WITH (NOLOCK)
     WHERE PA.predio_id = P.predio_id AND PA.estado = 1
 ) L
 WHERE P.estado=1
   AND (P.uot_id=@nUotId OR EXISTS(SELECT 1 FROM prod.PredioAmbito A
       WHERE A.predio_id=P.predio_id AND A.uot_id=@nUotId AND A.estado=1))
   AND (@nPredioId IS NULL OR P.predio_id=@nPredioId)
   AND (@nSalidaId IS NULL OR (
       EXISTS (SELECT 1 FROM prod.PredioAmbito A WHERE A.predio_id=P.predio_id AND A.uot_id=@nUotId
           AND A.estado=1 AND A.convenio_uot_organizacion_id IS NULL)
       AND EXISTS (SELECT 1 FROM campo.SalidaDestinoE2 D WHERE D.salida_campo_id=@nSalidaId
           AND D.incorporado_en_campo=0 AND D.titular_autorizado_id=campo.FN_SalidaPredio_Titular(P.predio_id))
       AND NOT EXISTS (SELECT 1 FROM campo.SalidaDestinoE2 D WHERE D.salida_campo_id=@nSalidaId AND D.predio_id=P.predio_id)))
   AND (@cBuscar IS NULL OR P.nombre LIKE N'%'+@cBuscar+N'%' OR P.codigo LIKE N'%'+@cBuscar+N'%' OR T.productor LIKE N'%'+@cBuscar+N'%' OR L.parcelas LIKE N'%'+@cBuscar+N'%')
 ORDER BY P.nombre,P.predio_id;
END;
GO
