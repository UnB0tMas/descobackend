-- Definición vigente de logistica.PA_BienInventario_Ins_CambioEstado (origen V826__AP_logistica.PA_BienInventario_Ins_CambioEstado.sql).
IF OBJECT_ID(N'[logistica].[PA_BienInventario_Ins_CambioEstado]') IS NOT NULL
BEGIN
    DROP PROCEDURE [logistica].[PA_BienInventario_Ins_CambioEstado];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : logistica.PA_BienInventario_Ins_CambioEstado
' Descripción            : Registra bien inventario para cambio estado.
' Aplicativo / Módulo    : DESCO / logistica
*******************************************************************************************************/
CREATE PROCEDURE [logistica].[PA_BienInventario_Ins_CambioEstado]
    @nUsuarioId BIGINT,
    @nBienInventarioId BIGINT,
    @cEstadoBien VARCHAR(20),
    @cMotivo NVARCHAR(500) = NULL,
    @bResultado BIT OUTPUT,
    @cMensaje NVARCHAR(300) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SELECT
        @bResultado = 0,
        @cMensaje = N'No se pudo cambiar el estado del recurso.';

    SELECT
        @cEstadoBien = UPPER(NULLIF(LTRIM(RTRIM(@cEstadoBien)), '')),
        @cMotivo = NULLIF(LTRIM(RTRIM(@cMotivo)), N'');

    IF @cEstadoBien IS NULL OR @cEstadoBien NOT IN
       (
           'DISPONIBLE',
           'ASIGNADO',
           'MANTENIMIENTO',
           'AVERIADO',
           'INACTIVO',
           'BAJA',
           'NO_DISPONIBLE',
           'PENDIENTE_PLACA'
       )
    BEGIN
        SET @cMensaje = N'El estado del recurso no es válido.';
        RETURN 1;
    END;

    IF @cMotivo IS NULL
    BEGIN
        SET @cMensaje = N'Indique el motivo del cambio de estado.';
        RETURN 1;
    END;

    DECLARE
        @nUotId BIGINT,
        @cEstadoActual VARCHAR(20),
        @bActivo BIT,
        @nTranEntrada INT = @@TRANCOUNT,
        @dAhora DATETIME2(0) = SYSUTCDATETIME();

    BEGIN TRY
        IF @nTranEntrada = 0
            BEGIN TRANSACTION;
        ELSE
            SAVE TRANSACTION BIEN_STATE_SAVE;

        SELECT
            @nUotId = uot_id,
            @cEstadoActual = estado_bien,
            @bActivo = estado
        FROM [logistica].[BienInventario] WITH (UPDLOCK, HOLDLOCK)
        WHERE bien_inventario_id = @nBienInventarioId;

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
            SET @cMensaje = N'No tiene permiso para modificar este recurso.';
            RAISERROR(N'%s', 16, 1, @cMensaje);
        END;


        DECLARE @EsVehiculo BIT=CASE WHEN EXISTS(
            SELECT 1 FROM logistica.BienInventario B JOIN logistica.TipoBien T ON T.tipo_bien_id=B.tipo_bien_id
            WHERE B.bien_inventario_id=@nBienInventarioId AND UPPER(T.nombre) COLLATE Modern_Spanish_CI_AI=N'VEHICULO'
        ) THEN 1 ELSE 0 END;
        IF @EsVehiculo=1 AND @cEstadoBien IN('DISPONIBLE','ASIGNADO')
           AND NOT EXISTS(SELECT 1 FROM logistica.Vehiculo WHERE vehiculo_id=@nBienInventarioId AND estado=1 AND NULLIF(LTRIM(RTRIM(placa)),'') IS NOT NULL)
        BEGIN
            SET @cMensaje = N'Registre la placa antes de habilitar o asignar el vehículo.';
            RAISERROR(N'%s', 16, 1, @cMensaje);
        END;
        IF @cEstadoBien='PENDIENTE_PLACA' AND @EsVehiculo=0
        BEGIN
            SET @cMensaje = N'El estado pendiente de placa solo corresponde a vehículos.';
            RAISERROR(N'%s', 16, 1, @cMensaje);
        END;
        IF @cEstadoBien = 'ASIGNADO'
           AND EXISTS
           (
               SELECT 1
               FROM [logistica].[BienIncidente]
               WHERE bien_inventario_id = @nBienInventarioId
                 AND estado = 1
                 AND estado_incidente IN ('ABIERTO', 'EN_ATENCION')
                 AND tipo_incidente <> 'OTRO'
           )
        BEGIN
            SET @cMensaje = N'No puede asignar un bien con incidencias abiertas.';
            RAISERROR(N'%s', 16, 1, @cMensaje);
        END;

        IF ISNULL(@bActivo, 0) = 0
           AND @cEstadoActual <> 'BAJA'
        BEGIN
            SET @cMensaje = N'El recurso no está disponible para cambiar de estado.';
            RAISERROR(N'%s', 16, 1, @cMensaje);
        END;

        IF @cEstadoBien NOT IN ('INACTIVO', 'DISPONIBLE', 'BAJA')
           AND EXISTS
           (
               SELECT 1
               FROM [logistica].[BienIncidente]
               WHERE bien_inventario_id = @nBienInventarioId
                 AND estado = 1
                 AND estado_incidente IN ('ABIERTO', 'EN_ATENCION')
                 AND tipo_incidente IN ('PERDIDA', 'ROBO')
           )
        BEGIN
            SET @cMensaje = N'El bien tiene una incidencia de robo o pérdida pendiente.';
            RAISERROR(N'%s', 16, 1, @cMensaje);
        END;

        SET @dAhora = SYSUTCDATETIME();

        IF @cEstadoActual <> @cEstadoBien
        BEGIN
            UPDATE [logistica].[BienEstadoHistorial]
               SET fecha_hasta = COALESCE(fecha_hasta, @dAhora),
                   estado = 0
             WHERE bien_inventario_id = @nBienInventarioId
               AND estado = 1
               AND fecha_hasta IS NULL;

            INSERT [logistica].[BienEstadoHistorial]
            (
                bien_inventario_id,
                estado_bien,
                fecha_desde,
                motivo,
                usuario_id,
                estado
            )
            VALUES
            (
                @nBienInventarioId,
                @cEstadoBien,
                @dAhora,
                @cMotivo,
                @nUsuarioId,
                1
            );

            UPDATE [logistica].[BienInventario]
               SET estado_bien = @cEstadoBien,
                   estado =
                       CASE
                           WHEN @cEstadoBien = 'BAJA' THEN 0
                           ELSE 1
                       END
             WHERE bien_inventario_id = @nBienInventarioId;
        END;

        /*
         * MANTENIMIENTO es una situación operativa, no solo una etiqueta:
         * abre o pone en atención una incidencia de mantenimiento.
         */
        IF @cEstadoBien = 'MANTENIMIENTO'
        BEGIN
            UPDATE [logistica].[BienIncidente]
               SET estado_incidente = 'EN_ATENCION'
             WHERE bien_inventario_id = @nBienInventarioId
               AND estado = 1
               AND estado_incidente = 'ABIERTO'
               AND tipo_incidente IN
                   ('AVERIA', 'ACCIDENTE', 'MANTENIMIENTO');

            IF NOT EXISTS
            (
                SELECT 1
                FROM [logistica].[BienIncidente]
                WHERE bien_inventario_id = @nBienInventarioId
                  AND tipo_incidente = 'MANTENIMIENTO'
                  AND estado = 1
                  AND estado_incidente IN ('ABIERTO', 'EN_ATENCION')
            )
            BEGIN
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
                    'MANTENIMIENTO',
                    @dAhora,
                    @cMotivo,
                    NULL,
                    'EN_ATENCION',
                    @nUsuarioId,
                    1
                );
            END;
        END;

        /*
         * Si se marca AVERIADO manualmente y no existe una incidencia
         * operativa, se crea una para conservar trazabilidad.
         */
        IF @cEstadoBien = 'AVERIADO'
           AND NOT EXISTS
           (
               SELECT 1
               FROM [logistica].[BienIncidente]
               WHERE bien_inventario_id = @nBienInventarioId
                 AND tipo_incidente IN ('AVERIA', 'ACCIDENTE')
                 AND estado = 1
                 AND estado_incidente IN ('ABIERTO', 'EN_ATENCION')
           )
        BEGIN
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
                'AVERIA',
                @dAhora,
                @cMotivo,
                NULL,
                'ABIERTO',
                @nUsuarioId,
                1
            );
        END;

        /*
         * Volver a DISPONIBLE significa que el evento operativo terminó.
         */
        IF @cEstadoBien = 'DISPONIBLE'
        BEGIN
            UPDATE [logistica].[BienIncidente]
               SET estado_incidente = 'RESUELTO',
                   fecha_cierre = COALESCE(fecha_cierre, @dAhora),
                   usuario_cierre_id =
                       COALESCE(usuario_cierre_id, @nUsuarioId),
                   solucion =
                       COALESCE(NULLIF(solucion, N''), @cMotivo)
             WHERE bien_inventario_id = @nBienInventarioId
               AND estado = 1
               AND estado_incidente IN ('ABIERTO', 'EN_ATENCION');
        END;

        /*
         * La BAJA cierra definitivamente cualquier incidencia pendiente.
         */
        IF @cEstadoBien = 'BAJA'
        BEGIN
            UPDATE [logistica].[BienIncidente]
               SET estado_incidente = 'CERRADO',
                   fecha_cierre = COALESCE(fecha_cierre, @dAhora),
                   usuario_cierre_id =
                       COALESCE(usuario_cierre_id, @nUsuarioId),
                   solucion =
                       COALESCE(
                           NULLIF(solucion, N''),
                           N'Incidencia cerrada por baja del bien. '
                           + @cMotivo
                       )
             WHERE bien_inventario_id = @nBienInventarioId
               AND estado = 1
               AND estado_incidente IN ('ABIERTO', 'EN_ATENCION');
        END;

        IF @nTranEntrada = 0
            COMMIT TRANSACTION;

        SELECT
            @bResultado = 1,
            @cMensaje =
                CASE
                    WHEN @cEstadoActual = @cEstadoBien
                        THEN N'El recurso ya se encuentra en el estado indicado.'
                    ELSE N'Estado del recurso actualizado correctamente.'
                END;

        RETURN 0;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
        BEGIN
            IF @nTranEntrada = 0
                ROLLBACK TRANSACTION;
            ELSE IF XACT_STATE() = 1
                ROLLBACK TRANSACTION BIEN_STATE_SAVE;
        END;

        SET @bResultado = 0;
        IF ERROR_NUMBER() <> 50000 OR @cMensaje = N'No se pudo cambiar el estado del recurso.'
            SET @cMensaje = N'No se pudo cambiar el estado del recurso. Intente nuevamente.';

        RETURN 1;
    END CATCH;
END;
GO
