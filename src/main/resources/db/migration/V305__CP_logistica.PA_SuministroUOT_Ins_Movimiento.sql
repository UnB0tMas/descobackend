-- Definición vigente de logistica.PA_SuministroUOT_Ins_Movimiento (origen V833__AP_logistica.PA_SuministroUOT_Ins_Movimiento.sql).
IF OBJECT_ID(N'[logistica].[PA_SuministroUOT_Ins_Movimiento]') IS NOT NULL
BEGIN
    DROP PROCEDURE [logistica].[PA_SuministroUOT_Ins_Movimiento];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Registra el movimiento y su sustento opcional en la misma escritura.
CREATE PROCEDURE logistica.PA_SuministroUOT_Ins_Movimiento
    @nUsuarioId BIGINT,
    @nSesionUsuarioId BIGINT,
    @nUotId BIGINT,
    @nSuministroId BIGINT,
    @cTipo VARCHAR(30),
    @nCantidad DECIMAL(19,3),
    @cDocumento NVARCHAR(120) = NULL,
    @cObservacion NVARCHAR(300) = NULL,
    @nMovimientoId BIGINT OUTPUT,
    @bResultado BIT OUTPUT,
    @cMensaje NVARCHAR(300) OUTPUT,
    @cCodigoRespuesta VARCHAR(60) = NULL OUTPUT,
    @nHttpRespuesta SMALLINT = NULL OUTPUT,
    @nArchivoSustentoId BIGINT = NULL,
    @cMotivoSalida VARCHAR(30) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT @nMovimientoId = NULL, @bResultado = 0,
           @cMensaje = N'No se pudo registrar el movimiento.',
           @cCodigoRespuesta = 'SUMINISTRO_MOVIMIENTO_NO_CREADO', @nHttpRespuesta = 400;
    DECLARE @Uot BIGINT = @nUotId, @General BIT, @Ok BIT, @Msg NVARCHAR(300),
            @Disponible DECIMAL(19,3), @NombreArchivo NVARCHAR(255),
            @Propia BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    EXEC seg.PA_UOT_Sel_ResolverContextoSesion @nUsuarioId, @nSesionUsuarioId, @Uot,
         'INVENTARIO_EDITAR', 1, @Uot OUTPUT, @General OUTPUT, @Ok OUTPUT, @Msg OUTPUT;
    IF ISNULL(@Ok, 0) = 0
    BEGIN
        SET @cMensaje = @Msg;
        RETURN 1;
    END;
    SET @cTipo = UPPER(NULLIF(LTRIM(RTRIM(@cTipo)), ''));
    IF @cTipo IS NULL OR @cTipo NOT IN ('ENTRADA','AJUSTE_ENTRADA','AJUSTE_SALIDA') OR @nCantidad IS NULL OR @nCantidad <= 0
    BEGIN
        SET @cMensaje = N'El movimiento no es válido.';
        RETURN 1;
    END;
    SET @cMotivoSalida = UPPER(NULLIF(LTRIM(RTRIM(@cMotivoSalida)), ''));
    IF @cTipo = 'AJUSTE_SALIDA'
    BEGIN
        IF @cMotivoSalida IS NULL OR @cMotivoSalida NOT IN ('CONSUMO_INTERNO','ROBO','PERDIDA','AVERIA','VENCIMIENTO','DETERIORO','OTRO')
        BEGIN
            SELECT @cMensaje = N'Seleccione un motivo de salida.',
                   @cCodigoRespuesta = 'MOTIVO_SALIDA_INVALIDO';
            RETURN 1;
        END;
        IF @cMotivoSalida IN ('ROBO','PERDIDA','AVERIA','VENCIMIENTO','DETERIORO','OTRO')
           AND NULLIF(LTRIM(RTRIM(@cObservacion)), N'') IS NULL
        BEGIN
            SELECT @cMensaje = N'Ingrese el detalle de la salida.',
                   @cCodigoRespuesta = 'DETALLE_SALIDA_REQUERIDO';
            RETURN 1;
        END;
    END
    ELSE
    BEGIN
        SET @cMotivoSalida = NULL;
    END;
    BEGIN TRY
        IF @Propia = 1 BEGIN TRANSACTION;
        IF NOT EXISTS (SELECT 1 FROM logistica.Suministro WITH (UPDLOCK, HOLDLOCK)
                       WHERE suministro_id = @nSuministroId AND uot_id = @Uot AND estado = 1)
        BEGIN
            SELECT @cMensaje = N'El suministro no está disponible en la UOT.', @nHttpRespuesta = 404;
        END
        ELSE
        BEGIN
            SELECT @Disponible = stock_disponible FROM logistica.SuministroSaldo WITH (UPDLOCK, HOLDLOCK)
            WHERE suministro_id = @nSuministroId;
            IF @cTipo = 'AJUSTE_SALIDA' AND @nCantidad > ISNULL(@Disponible, 0)
            BEGIN
                SELECT @cMensaje = N'La cantidad supera el stock disponible.',
                       @cCodigoRespuesta = 'STOCK_INSUFICIENTE', @nHttpRespuesta = 409;
            END
            ELSE
            BEGIN
                IF @nArchivoSustentoId IS NOT NULL
                BEGIN
                    SELECT @NombreArchivo = A.nombre_original
                    FROM archivo.Archivo A WITH (UPDLOCK, HOLDLOCK)
                    WHERE A.archivo_id = @nArchivoSustentoId AND A.uot_id = @Uot
                      AND A.usuario_id = @nUsuarioId AND A.estado = 1
                      AND A.proveedor_almacenamiento = 'LOCAL' AND A.categoria = 'DOCUMENTO'
                      AND A.tipo_evidencia = 'SUMINISTRO_MOVIMIENTO'
                      AND NOT EXISTS (SELECT 1 FROM logistica.SuministroMovimiento M
                                      WHERE M.archivo_sustento_id = A.archivo_id);
                END;
                IF @nArchivoSustentoId IS NOT NULL AND @NombreArchivo IS NULL
                BEGIN
                    SELECT @cMensaje = N'El documento no está disponible.', @cCodigoRespuesta = 'ARCHIVO_INVALIDO';
                END
                ELSE
                BEGIN
                    INSERT logistica.SuministroMovimiento
                        (suministro_id, uot_id, recurso_programado_id, tipo_movimiento, cantidad,
                         fecha_hora, usuario_id, documento_referencia, observacion, estado, archivo_sustento_id, motivo_salida)
                    VALUES (@nSuministroId, @Uot, NULL, @cTipo, @nCantidad, SYSUTCDATETIME(), @nUsuarioId,
                            COALESCE(LEFT(@NombreArchivo,120), NULLIF(LTRIM(RTRIM(@cDocumento)),N'')),
                            NULLIF(LTRIM(RTRIM(@cObservacion)),N''), 1, @nArchivoSustentoId, @cMotivoSalida);
                    SET @nMovimientoId = SCOPE_IDENTITY();
                    SELECT @bResultado = 1, @cMensaje = N'Movimiento registrado.',
                           @cCodigoRespuesta = 'SUMINISTRO_MOVIMIENTO_CREADO', @nHttpRespuesta = 201;
                END;
            END;
        END;
        IF @Propia = 1 COMMIT TRANSACTION;
        IF @bResultado = 1 RETURN 0;
        RETURN 1;
    END TRY
    BEGIN CATCH
        IF @Propia = 1 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
