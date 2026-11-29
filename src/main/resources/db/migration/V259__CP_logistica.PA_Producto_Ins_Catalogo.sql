-- Definición vigente de logistica.PA_Producto_Ins_Catalogo (origen V818__AP_logistica.PA_Producto_Ins_Catalogo.sql).
IF OBJECT_ID(N'[logistica].[PA_Producto_Ins_Catalogo]') IS NOT NULL
BEGIN
    DROP PROCEDURE [logistica].[PA_Producto_Ins_Catalogo];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : logistica.PA_Producto_Ins_Catalogo
' Descripción            : Registra producto para catalogo.
' Aplicativo / Módulo    : DESCO / logistica
*******************************************************************************************************/
CREATE PROCEDURE [logistica].[PA_Producto_Ins_Catalogo]
    @nUsuarioId BIGINT, @nUotId BIGINT, @cCodigo VARCHAR(50),
    @cNombre NVARCHAR(180), @cDescripcion NVARCHAR(700)=NULL,
    @cUnidad VARCHAR(20), @cCategoria NVARCHAR(100)=NULL,
    @bPermiteVenta BIT=0, @nPrecioVenta DECIMAL(19,4)=NULL, @cMonedaVenta CHAR(3)=NULL, @gClaveIdempotencia UNIQUEIDENTIFIER,
    @nProductoId BIGINT OUTPUT, @bResultado BIT OUTPUT,
    @cMensaje NVARCHAR(300) OUTPUT, @cCodigoRespuesta VARCHAR(60)=NULL OUTPUT,
    @nHttpRespuesta SMALLINT=NULL OUTPUT, @bRequiereLote BIT=0, @bControlaVencimiento BIT=0, @nSuministroId BIGINT=NULL, @bPermiteSalidaTecnica BIT=NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    SELECT @nProductoId=NULL,@bResultado=0,@cMensaje=N'No se pudo registrar el producto.',
           @cCodigoRespuesta='PRODUCTO_NO_CREADO',@nHttpRespuesta=400;
    SELECT @cCodigo=UPPER(NULLIF(LTRIM(RTRIM(@cCodigo)),'')),
           @cNombre=NULLIF(LTRIM(RTRIM(@cNombre)),N''),
           @cUnidad=UPPER(NULLIF(LTRIM(RTRIM(@cUnidad)),'')),
           @cCategoria=UPPER(NULLIF(LTRIM(RTRIM(@cCategoria)),N'')),
           @cDescripcion=NULLIF(LTRIM(RTRIM(@cDescripcion)),N'');
    IF @nUsuarioId IS NULL OR @nUotId IS NULL OR @gClaveIdempotencia IS NULL
       OR @cCodigo IS NULL OR @cNombre IS NULL OR @cUnidad IS NULL
    BEGIN SET @cMensaje=N'Complete los datos del catálogo.'; RETURN 1; END;
    IF seg.FN_Usuario_TienePermisoUOT(@nUsuarioId,@nUotId,'PRODUCTOS_CREAR')=0
    BEGIN SELECT @cMensaje=N'No tiene permiso para crear productos.',@cCodigoRespuesta='NO_AUTORIZADO',@nHttpRespuesta=403; RETURN 1; END;
    IF NOT EXISTS(SELECT 1 FROM org.UOT WHERE uot_id=@nUotId AND estado=1)
    BEGIN SET @cMensaje=N'La UOT no está disponible.'; RETURN 1; END;
    IF NOT EXISTS(SELECT 1 FROM config.CatalogoRecursoValor WHERE catalogo='UNIDAD_MEDIDA' AND codigo=@cUnidad AND estado=1)
    BEGIN SET @cMensaje=N'Unidad de medida no válida.'; RETURN 1; END;
    IF @cCategoria IS NOT NULL AND NOT EXISTS(SELECT 1 FROM config.CatalogoRecursoValor WHERE catalogo='CATEGORIA_PRODUCTO' AND codigo=@cCategoria AND estado=1)
    BEGIN SET @cMensaje=N'Categoría no válida.'; RETURN 1; END;

    IF @nPrecioVenta IS NOT NULL OR @cMonedaVenta IS NOT NULL
    BEGIN SET @cMensaje=N'Defina el precio de venta desde Almacen.'; RETURN 1; END;
    SELECT @nProductoId=producto_id FROM logistica.Producto WHERE clave_idempotencia=@gClaveIdempotencia;
    IF @nProductoId IS NOT NULL
    BEGIN SELECT @bResultado=1,@cMensaje=N'Producto registrado previamente.',@cCodigoRespuesta='PRODUCTO_CREADO',@nHttpRespuesta=200; RETURN 0; END;
    BEGIN TRY
        BEGIN TRANSACTION;

        -- La identidad técnica se reutiliza sin mover existencias.
        IF @nSuministroId IS NOT NULL
        BEGIN
            IF ISNULL(seg.FN_Usuario_TienePermisoUOT(@nUsuarioId,@nUotId,'INVENTARIO_EDITAR'),0)<>1
            BEGIN
                SELECT @cMensaje=N'No tiene permiso para vincular suministros.',
                       @cCodigoRespuesta='NO_AUTORIZADO',@nHttpRespuesta=403;
                ROLLBACK TRANSACTION;
                RETURN 1;
            END;
            IF NOT EXISTS(SELECT 1 FROM logistica.Suministro WITH (UPDLOCK,HOLDLOCK)
                          WHERE suministro_id=@nSuministroId AND uot_id=@nUotId
                            AND estado=1 AND producto_id IS NULL)
            BEGIN
                SELECT @cMensaje=N'El suministro ya no está disponible para vincular.',
                       @cCodigoRespuesta='SUMINISTRO_NO_DISPONIBLE',@nHttpRespuesta=409;
                ROLLBACK TRANSACTION;
                RETURN 1;
            END;
            SELECT @cNombre=nombre,@cUnidad=unidad_medida
            FROM logistica.Suministro WITH (UPDLOCK,HOLDLOCK)
            WHERE suministro_id=@nSuministroId AND uot_id=@nUotId;
            IF EXISTS(SELECT 1 FROM logistica.Producto WITH (UPDLOCK,HOLDLOCK)
                      WHERE unidad_medida=@cUnidad AND
                        LEFT(nombre,150) COLLATE Modern_Spanish_CI_AI=@cNombre COLLATE Modern_Spanish_CI_AI)
            BEGIN
                SELECT @cMensaje=N'Ya existe un producto con estos datos. Vincúlelo desde Suministros.',
                       @cCodigoRespuesta='PRODUCTO_IDENTIDAD_EXISTENTE',@nHttpRespuesta=409;
                ROLLBACK TRANSACTION;
                RETURN 1;
            END;
        END
        ELSE IF EXISTS(SELECT 1 FROM logistica.Suministro WITH (UPDLOCK,HOLDLOCK)
                       WHERE uot_id=@nUotId AND estado=1 AND unidad_medida=@cUnidad
                         AND nombre COLLATE Modern_Spanish_CI_AI=LEFT(@cNombre,150) COLLATE Modern_Spanish_CI_AI)
        BEGIN
            SELECT @cMensaje=N'Ya existe un suministro con estos datos. Seleccione el registro existente.',
                   @cCodigoRespuesta='SUMINISTRO_IDENTIDAD_EXISTENTE',@nHttpRespuesta=409;
            ROLLBACK TRANSACTION;
            RETURN 1;
        END;
        IF EXISTS(SELECT 1 FROM logistica.Producto WITH (UPDLOCK,HOLDLOCK)
                  WHERE unidad_medida=@cUnidad AND nombre COLLATE Modern_Spanish_CI_AI=@cNombre COLLATE Modern_Spanish_CI_AI)
        BEGIN
            SELECT @cMensaje=N'Ya existe un producto con estos datos. Utilice el registro existente.',
                   @cCodigoRespuesta='PRODUCTO_IDENTIDAD_EXISTENTE',@nHttpRespuesta=409;
            ROLLBACK TRANSACTION;
            RETURN 1;
        END;
        IF EXISTS (SELECT 1 FROM logistica.Producto WITH (UPDLOCK,HOLDLOCK) WHERE codigo=@cCodigo)
        BEGIN SELECT @cMensaje=N'El código ya existe.',@cCodigoRespuesta='PRODUCTO_CODIGO_DUPLICADO',@nHttpRespuesta=409; ROLLBACK; RETURN 1; END;
        INSERT INTO logistica.Producto(codigo,nombre,descripcion,unidad_medida,categoria,permite_venta,estado,clave_idempotencia,requiere_lote,controla_vencimiento)
        VALUES(@cCodigo,@cNombre,@cDescripcion,@cUnidad,@cCategoria,ISNULL(@bPermiteVenta,0),1,@gClaveIdempotencia,ISNULL(@bRequiereLote,0),ISNULL(@bControlaVencimiento,0));
        SET @nProductoId=CONVERT(BIGINT,SCOPE_IDENTITY());
        IF @nSuministroId IS NOT NULL
        BEGIN
            UPDATE logistica.Suministro
               SET producto_id=@nProductoId,
                   permite_salida_tecnica=COALESCE(@bPermiteSalidaTecnica,permite_salida_tecnica)
             WHERE suministro_id=@nSuministroId AND uot_id=@nUotId AND producto_id IS NULL AND estado=1;
            IF @@ROWCOUNT<>1
                THROW 51067,N'El suministro ya no está disponible para vincular.',1;
        END
        ELSE
        BEGIN
            INSERT logistica.Suministro(uot_id,codigo,nombre,unidad_medida,estado,stock_minimo,producto_id,permite_salida_tecnica)
            VALUES(@nUotId,CONCAT('TMP-S-',REPLACE(CONVERT(VARCHAR(36),NEWID()),'-','')),
                   LEFT(@cNombre,150),@cUnidad,1,0,@nProductoId,COALESCE(@bPermiteSalidaTecnica,0));
            SET @nSuministroId=CONVERT(BIGINT,SCOPE_IDENTITY());
            UPDATE logistica.Suministro
               SET codigo=logistica.FN_CodigoRecursoUOT(@nUotId,LEFT(@cNombre,150),@nSuministroId)
             WHERE suministro_id=@nSuministroId;
        END;
        IF @bPermiteVenta=1
        BEGIN
            INSERT logistica.Suministro(uot_id,codigo,nombre,unidad_medida,estado,stock_minimo,producto_id,permite_salida_tecnica)
            SELECT U.uot_id,CONCAT('TMP-S-',REPLACE(CONVERT(VARCHAR(36),NEWID()),'-','')),
                   LEFT(@cNombre,150),@cUnidad,1,0,@nProductoId,0
            FROM org.UOT U WITH (NOLOCK)
            WHERE U.estado=1 AND U.uot_id<>@nUotId
              AND NOT EXISTS(SELECT 1 FROM logistica.Suministro S WITH (UPDLOCK,HOLDLOCK)
                             WHERE S.uot_id=U.uot_id AND (S.producto_id=@nProductoId OR
                             (S.producto_id IS NULL AND S.estado=1 AND S.nombre=LEFT(@cNombre,150)
                              AND S.unidad_medida=@cUnidad)));
            UPDATE logistica.Suministro SET codigo=logistica.FN_CodigoRecursoUOT(uot_id,nombre,suministro_id)
            WHERE producto_id=@nProductoId AND codigo LIKE 'TMP-S-%';
        END;
        COMMIT;
        SELECT @bResultado=1,@cMensaje=N'Producto agregado al catálogo.',@cCodigoRespuesta='PRODUCTO_CREADO',@nHttpRespuesta=201;
        RETURN 0;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        IF ERROR_NUMBER() IN(2601,2627)
            SELECT @cMensaje=N'Código o solicitud duplicada.',@cCodigoRespuesta='PRODUCTO_DUPLICADO',@nHttpRespuesta=409;
        SET @nProductoId=NULL;
        RETURN 1;
    END CATCH;
END;
GO
