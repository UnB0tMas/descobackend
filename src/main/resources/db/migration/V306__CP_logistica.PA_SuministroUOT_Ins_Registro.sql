-- Definición vigente de logistica.PA_SuministroUOT_Ins_Registro (origen V819__AP_logistica.PA_SuministroUOT_Ins_Registro.sql).
IF OBJECT_ID(N'[logistica].[PA_SuministroUOT_Ins_Registro]') IS NOT NULL
BEGIN
    DROP PROCEDURE [logistica].[PA_SuministroUOT_Ins_Registro];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : logistica.PA_SuministroUOT_Ins_Registro
' Descripción            : Registra suministro por UOT.
' Aplicativo / Módulo    : DESCO / Logística
*******************************************************************************************************/
CREATE PROCEDURE [logistica].[PA_SuministroUOT_Ins_Registro]
    @nUsuarioId BIGINT,
    @nSesionUsuarioId BIGINT,
    @nUotId BIGINT,
    @cCodigo VARCHAR(40),
    @cNombre NVARCHAR(150),
    @cUnidad VARCHAR(20),
    @nStockInicial DECIMAL(19,3) = 0,
    @nStockMinimo DECIMAL(19,3) = 0,
    @nProductoId BIGINT = NULL,
    @nSuministroId BIGINT OUTPUT,
    @bResultado BIT OUTPUT,
    @cMensaje NVARCHAR(300) OUTPUT,
    @cCodigoRespuesta VARCHAR(60) = NULL OUTPUT,
    @nHttpRespuesta SMALLINT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SELECT
        @nSuministroId = NULL,
        @bResultado = 0,
        @cMensaje = N'No se pudo registrar el suministro.',
        @cCodigoRespuesta = 'SUMINISTRO_NO_CREADO',
        @nHttpRespuesta = 400;

    DECLARE
        @nUotResuelta BIGINT = @nUotId,
        @bModoGeneral BIT,
        @bContextoOk BIT,
        @cMensajeContexto NVARCHAR(300);

    EXEC [seg].[PA_UOT_Sel_ResolverContextoSesion]
        @nUsuarioId = @nUsuarioId,
        @nSesionUsuarioId = @nSesionUsuarioId,
        @nUotSolicitada = @nUotResuelta,
        @cCodigoPermiso = 'INVENTARIO_CREAR',
        @bRequiereUot = 1,
        @nUotId = @nUotResuelta OUTPUT,
        @bModoGeneral = @bModoGeneral OUTPUT,
        @bResultado = @bContextoOk OUTPUT,
        @cMensaje = @cMensajeContexto OUTPUT;

    IF ISNULL(@bContextoOk, 0) = 0
    BEGIN
        SET @cMensaje = COALESCE(NULLIF(@cMensajeContexto, N''), @cMensaje);
        RETURN 1;
    END;

    SET @cCodigo = UPPER(NULLIF(LTRIM(RTRIM(@cCodigo)), ''));
    SET @cNombre = NULLIF(LTRIM(RTRIM(@cNombre)), N'');
    SET @cUnidad = UPPER(NULLIF(LTRIM(RTRIM(@cUnidad)), ''));
    SET @nStockInicial = COALESCE(@nStockInicial, 0);
    SET @nStockMinimo = COALESCE(@nStockMinimo, 0);

    IF @nProductoId IS NOT NULL
    BEGIN
        IF @nStockInicial IS NULL OR @nStockInicial <> 0
        BEGIN
            SELECT @cMensaje = N'El producto vinculado debe empezar sin stock técnico.',
                   @cCodigoRespuesta = 'SUMINISTRO_STOCK_INICIAL_NO_VALIDO', @nHttpRespuesta = 409;
            RETURN 1;
        END;
        IF EXISTS(SELECT 1 FROM logistica.Suministro WITH (NOLOCK)
                  WHERE uot_id = @nUotResuelta AND producto_id = @nProductoId)
        BEGIN
            SELECT @cMensaje = N'El producto ya está vinculado a un suministro.',
                   @cCodigoRespuesta = 'SUMINISTRO_PRODUCTO_VINCULADO', @nHttpRespuesta = 409;
            RETURN 1;
        END;
        SELECT @cNombre = NULL, @cUnidad = NULL;
        SELECT @cNombre = LEFT(P.nombre,150), @cUnidad = P.unidad_medida
        FROM logistica.Producto P WITH (NOLOCK)
        WHERE P.producto_id = @nProductoId AND P.estado = 1;
        IF @cNombre IS NULL OR @cUnidad IS NULL
        BEGIN
            SELECT @cMensaje = N'El producto no está disponible para esta UOT.',
                   @cCodigoRespuesta = 'SUMINISTRO_PRODUCTO_NO_VALIDO', @nHttpRespuesta = 404;
            RETURN 1;
        END;
    END;

    /* El código definitivo depende del ID. */
    SET @cCodigo =
        CONCAT(
            'TMP-S-',
            REPLACE(CONVERT(VARCHAR(36), NEWID()), '-', '')
        );

    IF @cNombre IS NULL OR @cUnidad IS NULL
       OR @nStockInicial < 0 OR @nStockMinimo < 0
    BEGIN
        SET @cMensaje = N'Complete correctamente los datos del suministro.';
        RETURN 1;
    END;

    IF NOT EXISTS
    (
        SELECT 1
        FROM [config].[CatalogoRecursoValor]
        WHERE catalogo = 'UNIDAD_MEDIDA'
          AND codigo = @cUnidad
          AND estado = 1
    )
    BEGIN
        SET @cMensaje = N'La unidad de medida seleccionada no está disponible.';
        RETURN 1;
    END;

    IF EXISTS
    (
        SELECT 1
        FROM [logistica].[Suministro]
        WHERE uot_id = @nUotResuelta
          AND codigo = @cCodigo
    )
    BEGIN
        SELECT
            @cMensaje = N'El código del suministro ya está registrado en esta UOT.',
            @cCodigoRespuesta = 'SUMINISTRO_DUPLICADO',
            @nHttpRespuesta = 409;
        RETURN 1;
    END;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- Valida de nuevo la identidad dentro de la transacción.
        IF @nProductoId IS NOT NULL
        BEGIN
            SELECT @cNombre=NULL,@cUnidad=NULL;
            SELECT @cNombre=LEFT(P.nombre,150),@cUnidad=P.unidad_medida
            FROM logistica.Producto P WITH (UPDLOCK,HOLDLOCK)
            WHERE P.producto_id=@nProductoId AND P.estado=1;
            IF @cNombre IS NULL OR @cUnidad IS NULL
            BEGIN
                SELECT @cMensaje=N'El producto no está disponible.',
                       @cCodigoRespuesta='SUMINISTRO_PRODUCTO_NO_VALIDO',@nHttpRespuesta=409;
                ROLLBACK TRANSACTION;
                RETURN 1;
            END;
        END
        ELSE IF EXISTS(SELECT 1 FROM logistica.Producto WITH (UPDLOCK,HOLDLOCK)
                       WHERE unidad_medida=@cUnidad AND estado=1
                         AND LEFT(nombre,150) COLLATE Modern_Spanish_CI_AI=@cNombre COLLATE Modern_Spanish_CI_AI)
        BEGIN
            SELECT @cMensaje=N'Ya existe un producto con estos datos. Seleccione el registro existente.',
                   @cCodigoRespuesta='PRODUCTO_IDENTIDAD_EXISTENTE',@nHttpRespuesta=409;
            ROLLBACK TRANSACTION;
            RETURN 1;
        END;
        IF EXISTS(SELECT 1 FROM logistica.Suministro WITH (UPDLOCK,HOLDLOCK)
                  WHERE uot_id=@nUotResuelta AND estado=1 AND unidad_medida=@cUnidad
                    AND nombre COLLATE Modern_Spanish_CI_AI=@cNombre COLLATE Modern_Spanish_CI_AI)
        BEGIN
            SELECT @cMensaje=N'Ya existe un suministro con estos datos. Utilice el registro existente.',
                   @cCodigoRespuesta='SUMINISTRO_IDENTIDAD_EXISTENTE',@nHttpRespuesta=409;
            ROLLBACK TRANSACTION;
            RETURN 1;
        END;

        IF @nProductoId IS NULL
        BEGIN
            INSERT logistica.Producto(codigo,nombre,unidad_medida,permite_venta,estado)
            VALUES(CONCAT('TEC-',REPLACE(CONVERT(VARCHAR(36),NEWID()),'-','')),@cNombre,@cUnidad,0,1);
            SET @nProductoId=CONVERT(BIGINT,SCOPE_IDENTITY());
        END;

        INSERT INTO [logistica].[Suministro]
        (
            uot_id,
            codigo,
            nombre,
            unidad_medida,
            estado,
            stock_minimo,
            producto_id
        )
        VALUES
        (
            @nUotResuelta,
            @cCodigo,
            @cNombre,
            @cUnidad,
            1,
            @nStockMinimo,
            @nProductoId
        );

        SET @nSuministroId = CONVERT(BIGINT, SCOPE_IDENTITY());

        SET @cCodigo =
            [logistica].[FN_CodigoRecursoUOT]
            (
                @nUotResuelta,
                @cNombre,
                @nSuministroId
            );

        UPDATE [logistica].[Suministro]
           SET codigo = @cCodigo
         WHERE suministro_id = @nSuministroId;


        IF @nStockInicial > 0
        BEGIN
            INSERT INTO [logistica].[SuministroMovimiento]
            (
                suministro_id,
                uot_id,
                recurso_programado_id,
                tipo_movimiento,
                cantidad,
                fecha_hora,
                usuario_id,
                documento_referencia,
                observacion,
                estado
            )
            VALUES
            (
                @nSuministroId,
                @nUotResuelta,
                NULL,
                'ENTRADA',
                @nStockInicial,
                SYSUTCDATETIME(),
                @nUsuarioId,
                N'STOCK_INICIAL',
                N'Stock inicial.',
                1
            );
        END
        ELSE IF NOT EXISTS
        (
            SELECT 1
            FROM [logistica].[SuministroSaldo]
            WHERE suministro_id = @nSuministroId
        )
        BEGIN
            INSERT INTO [logistica].[SuministroSaldo]
            (
                suministro_id,
                stock_actual,
                stock_reservado,
                fecha_actualizacion
            )
            VALUES
            (
                @nSuministroId,
                0,
                0,
                SYSUTCDATETIME()
            );
        END;

        COMMIT TRANSACTION;

        SELECT
            @bResultado = 1,
            @cMensaje = N'Suministro registrado correctamente.',
            @cCodigoRespuesta = 'SUMINISTRO_CREADO',
            @nHttpRespuesta = 201;

        RETURN 0;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;

        SET @nSuministroId = NULL;
        SET @bResultado = 0;

        IF ERROR_NUMBER() IN (2601, 2627)
        BEGIN
            SELECT
                @cMensaje = N'El código del suministro ya está registrado en esta UOT.',
                @cCodigoRespuesta = 'SUMINISTRO_DUPLICADO',
                @nHttpRespuesta = 409;
        END
        ELSE
        BEGIN
            SELECT
                @cMensaje = N'No se pudo registrar el suministro. Revise los datos e intente nuevamente.',
                @cCodigoRespuesta = 'SUMINISTRO_NO_CREADO',
                @nHttpRespuesta = 400;
        END;

        RETURN 1;
    END CATCH;
END;
GO
