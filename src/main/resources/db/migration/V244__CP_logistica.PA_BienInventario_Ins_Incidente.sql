-- Definición vigente de logistica.PA_BienInventario_Ins_Incidente (origen V827__AP_logistica.PA_BienInventario_Ins_Incidente.sql).
IF OBJECT_ID(N'[logistica].[PA_BienInventario_Ins_Incidente]') IS NOT NULL
BEGIN
    DROP PROCEDURE [logistica].[PA_BienInventario_Ins_Incidente];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : logistica.PA_BienInventario_Ins_Incidente
' Descripción            : Registra un incidente asociado a un bien de inventario.
' Aplicativo / Módulo    : DESCO / Logística
*******************************************************************************************************/
CREATE PROCEDURE [logistica].[PA_BienInventario_Ins_Incidente]
    @nUsuarioId BIGINT,
    @nBienInventarioId BIGINT,
    @cTipo VARCHAR(30),
    @dFechaHora DATETIME2(0),
    @cDescripcion NVARCHAR(700),
    @nCostoEstimado DECIMAL(19,4) = NULL,
    @nBienIncidenteId BIGINT OUTPUT,
    @bResultado BIT OUTPUT,
    @cMensaje NVARCHAR(300) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SELECT
        @nBienIncidenteId = NULL,
        @bResultado = 0,
        @cMensaje = N'No se pudo registrar el incidente.';

    SELECT
        @cTipo = UPPER(NULLIF(LTRIM(RTRIM(@cTipo)), '')),
        @cDescripcion = NULLIF(LTRIM(RTRIM(@cDescripcion)), N'');

    DECLARE
        @nUotId BIGINT,
        @cEstadoActual VARCHAR(20),
        @cMotivoEstado NVARCHAR(500),
        @cEstadoObjetivo VARCHAR(20),
        @bCambioEstado BIT,
        @cMensajeEstado NVARCHAR(300),
        @nTranEntrada INT = @@TRANCOUNT;

    IF @dFechaHora IS NULL
       OR @dFechaHora > SYSUTCDATETIME()
    BEGIN
        SET @cMensaje = N'La fecha del incidente no es válida.';
        RETURN 1;
    END;

    IF @cTipo IS NULL OR @cTipo NOT IN
       ('AVERIA', 'ACCIDENTE', 'PERDIDA', 'ROBO', 'MANTENIMIENTO', 'OTRO')
       OR @cDescripcion IS NULL
       OR (@nCostoEstimado IS NOT NULL AND @nCostoEstimado < 0)
    BEGIN
        SET @cMensaje = N'Complete correctamente los datos del incidente.';
        RETURN 1;
    END;

    SET @cEstadoObjetivo =
        CASE
            WHEN @cTipo IN ('AVERIA', 'ACCIDENTE') THEN 'AVERIADO'
            WHEN @cTipo IN ('PERDIDA', 'ROBO') THEN 'INACTIVO'
            WHEN @cTipo = 'MANTENIMIENTO' THEN 'MANTENIMIENTO'
            ELSE NULL
        END;

    BEGIN TRY
        IF @nTranEntrada = 0
            BEGIN TRANSACTION;
        ELSE
            SAVE TRANSACTION BIEN_INCIDENT_SAVE;

        SELECT @nUotId = uot_id, @cEstadoActual = estado_bien
        FROM [logistica].[BienInventario] WITH (UPDLOCK, HOLDLOCK)
        WHERE bien_inventario_id = @nBienInventarioId
          AND estado = 1
          AND estado_bien <> 'BAJA';

        IF @nUotId IS NULL
        BEGIN
            SET @cMensaje = N'El recurso no está disponible.';
            RAISERROR(N'%s', 16, 1, @cMensaje);
        END;

        IF ISNULL([seg].[FN_Usuario_TienePermisoUOT]
           (
               @nUsuarioId,
               @nUotId,
               'INVENTARIO_EDITAR'
           ), 0) = 0
        BEGIN
            SET @cMensaje =
                N'No tiene permiso para registrar incidentes en este recurso.';
            RAISERROR(N'%s', 16, 1, @cMensaje);
        END;

        -- Una incidencia informativa nunca modifica el estado ni su historial.
        -- Una incidencia menor no puede levantar la inactividad por robo o pérdida.
        IF @cEstadoObjetivo IS NOT NULL
           AND
           (
               @cEstadoActual = 'INACTIVO'
               OR EXISTS
               (
                   SELECT 1
                   FROM [logistica].[BienIncidente]
                   WHERE bien_inventario_id = @nBienInventarioId
                     AND estado = 1
                     AND estado_incidente IN ('ABIERTO', 'EN_ATENCION')
                     AND tipo_incidente IN ('PERDIDA', 'ROBO')
               )
           )
        BEGIN
            SET @cEstadoObjetivo = 'INACTIVO';
        END;

        INSERT [logistica].[BienIncidente]
        (
            bien_inventario_id,
            tipo_incidente,
            fecha_hora,
            descripcion,
            costo_estimado,
            estado_incidente,
            usuario_reporte_id,
            estado
        )
        VALUES
        (
            @nBienInventarioId,
            @cTipo,
            @dFechaHora,
            @cDescripcion,
            @nCostoEstimado,
            CASE
                WHEN @cTipo = 'MANTENIMIENTO' THEN 'EN_ATENCION'
                ELSE 'ABIERTO'
            END,
            @nUsuarioId,
            1
        );

        SET @nBienIncidenteId =
            CONVERT(BIGINT, SCOPE_IDENTITY());

        /*
         * El tipo de incidencia gobierna el estado operativo del bien.
         */
        IF @cEstadoObjetivo IS NOT NULL
        BEGIN
            SET @cMotivoEstado = LEFT(@cDescripcion, 500);

            EXEC [logistica].[PA_BienInventario_Ins_CambioEstado]
                @nUsuarioId = @nUsuarioId,
                @nBienInventarioId = @nBienInventarioId,
                @cEstadoBien = @cEstadoObjetivo,
                @cMotivo = @cMotivoEstado,
                @bResultado = @bCambioEstado OUTPUT,
                @cMensaje = @cMensajeEstado OUTPUT;

            IF ISNULL(@bCambioEstado, 0) = 0
            BEGIN
                SET @cMensaje = COALESCE(NULLIF(@cMensajeEstado, N''),
                    N'No se pudo actualizar el estado del bien.');
                RAISERROR(N'%s', 16, 1, @cMensaje);
            END;
        END;

        IF @nTranEntrada = 0
            COMMIT TRANSACTION;

        SELECT
            @bResultado = 1,
            @cMensaje = N'Incidente registrado correctamente.';

        RETURN 0;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
        BEGIN
            IF @nTranEntrada = 0
                ROLLBACK TRANSACTION;
            ELSE IF XACT_STATE() = 1
                ROLLBACK TRANSACTION BIEN_INCIDENT_SAVE;
        END;

        SET @nBienIncidenteId = NULL;
        SET @bResultado = 0;
        IF ERROR_NUMBER() <> 50000 OR @cMensaje = N'No se pudo registrar el incidente.'
            SET @cMensaje = N'No se pudo registrar el incidente. Intente nuevamente.';

        RETURN 1;
    END CATCH;
END;
GO
