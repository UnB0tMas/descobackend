-- Definición vigente de logistica.PA_ProgramacionProducto_Sel_Historial (origen V842__CP_logistica.PA_ProgramacionProducto_Sel_Historial.sql).
IF OBJECT_ID(N'[logistica].[PA_ProgramacionProducto_Sel_Historial]') IS NOT NULL
BEGIN
    DROP PROCEDURE [logistica].[PA_ProgramacionProducto_Sel_Historial];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Eventos reales por producto de una solicitud; no inventa registros históricos.
CREATE PROCEDURE logistica.PA_ProgramacionProducto_Sel_Historial
    @nUsuarioId BIGINT,@nProgramacionId BIGINT,@bResultado BIT OUTPUT,@cMensaje NVARCHAR(300) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @bResultado=0,@cMensaje=N'La solicitud no está disponible.';
    DECLARE @Uot BIGINT;
    SELECT @Uot=R.uot_id FROM logistica.ProgramacionProducto R WHERE R.programacion_producto_id=@nProgramacionId;
    IF @Uot IS NULL OR ISNULL(seg.FN_Usuario_TienePermisoUOT(@nUsuarioId,@Uot,'RECURSOS_VER'),0)<>1 RETURN;
    SELECT E.programacion_producto_evento_id eventoId,E.tipo_evento tipoEvento,E.cantidad,
        E.movimiento_inventario_id movimientoId,E.usuario_id usuarioId,U.nombre_usuario usuario,E.observacion,E.fecha_hora fechaHora
    FROM logistica.ProgramacionProductoEvento E
    LEFT JOIN seg.Usuario U ON U.usuario_id=E.usuario_id
    WHERE E.programacion_producto_id=@nProgramacionId ORDER BY E.programacion_producto_evento_id DESC;
    SELECT @bResultado=1,@cMensaje=N'Historial consultado.';
END;
GO
