IF OBJECT_ID(N'logistica.PA_ProgramacionProducto_Sel_Receptores', N'P') IS NOT NULL
    DROP PROCEDURE logistica.PA_ProgramacionProducto_Sel_Receptores;
GO

-- Catálogo general de receptores de la UOT, sin permisos de venta.
CREATE PROCEDURE logistica.PA_ProgramacionProducto_Sel_Receptores
    @nUsuarioId BIGINT,@nUotId BIGINT,@bResultado BIT OUTPUT,@cMensaje NVARCHAR(300) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @bResultado=0,@cMensaje=N'No tiene autorización para consultar receptores.';
    IF ISNULL(seg.FN_Usuario_TienePermisoUOT(@nUsuarioId,@nUotId,'RECURSOS_CREAR'),0)<>1 RETURN;
    SELECT E.empleado_id empleadoId,
        LTRIM(RTRIM(CONCAT(P.nombres,N' ',P.apellido_paterno,N' ',P.apellido_materno))) empleado
    FROM org.Empleado E WITH (NOLOCK)
    INNER JOIN org.Persona P WITH (NOLOCK) ON P.persona_id=E.empleado_id AND P.estado=1
    WHERE E.estado=1 AND (E.fecha_cese IS NULL OR E.fecha_cese>=CONVERT(DATE,SYSUTCDATETIME()))
      AND EXISTS(SELECT 1 FROM org.EmpleadoUOT EU WITH (NOLOCK) WHERE EU.empleado_id=E.empleado_id AND EU.uot_id=@nUotId AND EU.estado=1
        AND EU.fecha_desde<=CONVERT(DATE,SYSUTCDATETIME()) AND (EU.fecha_hasta IS NULL OR EU.fecha_hasta>=CONVERT(DATE,SYSUTCDATETIME())))
    ORDER BY empleado,E.empleado_id;
    SELECT @bResultado=1,@cMensaje=N'Receptores consultados.';
END;
GO
