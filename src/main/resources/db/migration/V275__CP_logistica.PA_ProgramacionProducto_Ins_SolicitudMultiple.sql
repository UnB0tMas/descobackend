-- Definición vigente de logistica.PA_ProgramacionProducto_Ins_SolicitudMultiple (origen V838__CP_logistica.PA_ProgramacionProducto_Ins_SolicitudMultiple.sql).
IF OBJECT_ID(N'[logistica].[PA_ProgramacionProducto_Ins_SolicitudMultiple]') IS NOT NULL
BEGIN
    DROP PROCEDURE [logistica].[PA_ProgramacionProducto_Ins_SolicitudMultiple];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Registra todos los productos o ninguno, reutilizando las validaciones vigentes.
CREATE PROCEDURE logistica.PA_ProgramacionProducto_Ins_SolicitudMultiple
    @nUsuarioId BIGINT, @nUotId BIGINT, @nAlmacenId BIGINT, @nEmpleadoId BIGINT,
    @cTipoActividad VARCHAR(30), @cActividad NVARCHAR(250), @cLugar NVARCHAR(300),
    @dInicio DATETIME2(0), @dFin DATETIME2(0), @nArchivoId BIGINT,
    @cObservacion NVARCHAR(500), @cDetalleJson NVARCHAR(MAX), @gClave UNIQUEIDENTIFIER,
    @nSolicitudId BIGINT OUTPUT, @bResultado BIT OUTPUT, @cMensaje NVARCHAR(300) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT @nSolicitudId=NULL,@bResultado=0,@cMensaje=N'Revise los datos de la solicitud.';
    IF ISNULL(seg.FN_Usuario_TienePermisoUOT(@nUsuarioId,@nUotId,'RECURSOS_CREAR'),0)<>1
    BEGIN
        SET @cMensaje=N'No tiene autorización para solicitar productos.';
        RETURN;
    END;
    IF @gClave IS NULL OR ISNULL(ISJSON(@cDetalleJson,ARRAY),0)<>1
       OR ISNULL(@cTipoActividad,'') NOT IN ('ADMINISTRATIVA','CAPACITACION','CAMPANIA','FERIA_EVENTO','GESTION_PRODUCTIVA','CONSUMO_INTERNO','OTRA')
        RETURN;
    DECLARE @Lineas TABLE (productoId BIGINT NULL, cantidad DECIMAL(19,3) NULL);
    INSERT INTO @Lineas(productoId,cantidad)
    SELECT TRY_CONVERT(BIGINT,JSON_VALUE(J.value,'$.productoId')),TRY_CONVERT(DECIMAL(19,3),JSON_VALUE(J.value,'$.cantidad'))
    FROM OPENJSON(@cDetalleJson) J WHERE J.type=5;
    IF (SELECT COUNT(1) FROM @Lineas) NOT BETWEEN 1 AND 50
       OR (SELECT COUNT(1) FROM @Lineas)<>(SELECT COUNT(1) FROM OPENJSON(@cDetalleJson))
       OR EXISTS(SELECT 1 FROM @Lineas WHERE productoId IS NULL OR productoId<=0 OR cantidad IS NULL OR cantidad<=0)
       OR EXISTS(SELECT productoId FROM @Lineas GROUP BY productoId HAVING COUNT(1)>1)
        RETURN;
    DECLARE @Canon NVARCHAR(MAX)=(SELECT productoId,cantidad FROM @Lineas ORDER BY productoId FOR JSON PATH);
    DECLARE @Hash VARBINARY(32)=HASHBYTES('SHA2_256', (SELECT @nUsuarioId usuario,@nUotId uot,@nAlmacenId almacen,
        @nEmpleadoId receptor,@cTipoActividad tipo,@cActividad actividad,@cLugar lugar,@dInicio inicio,@dFin fin,
        @nArchivoId archivo,@cObservacion observacion,JSON_QUERY(@Canon) detalle FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES));
    DECLARE @Lock INT,@LockName NVARCHAR(255)=CONCAT(N'DESCO:SOLICITUD:',CONVERT(VARCHAR(36),@gClave)),
        @Producto BIGINT,@Cantidad DECIMAL(19,3),@Id BIGINT,@Ok BIT,@Mensaje NVARCHAR(300),@ClaveLinea UNIQUEIDENTIFIER;
    BEGIN TRY
        SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
        BEGIN TRANSACTION;
        EXEC @Lock=sys.sp_getapplock @Resource=@LockName,@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
        IF @Lock<0 THROW 51140,N'La solicitud se está procesando. Reintente.',1;
        SELECT @nSolicitudId=MIN(R.programacion_producto_id)
        FROM logistica.ProgramacionProducto R WITH (UPDLOCK,HOLDLOCK) WHERE R.solicitud_grupo=@gClave;
        IF @nSolicitudId IS NOT NULL
        BEGIN
            IF EXISTS(SELECT 1 FROM logistica.ProgramacionProducto R WHERE R.solicitud_grupo=@gClave AND R.solicitud_hash<>@Hash)
                THROW 51140,N'La solicitud ya fue registrada con otros datos.',1;
            COMMIT TRANSACTION;
            SELECT @bResultado=1,@cMensaje=N'La solicitud ya fue registrada.';
            RETURN;
        END;
        WHILE EXISTS(SELECT 1 FROM @Lineas)
        BEGIN
            SELECT TOP(1) @Producto=productoId,@Cantidad=cantidad FROM @Lineas ORDER BY productoId;
            SET @ClaveLinea=CONVERT(UNIQUEIDENTIFIER,CONVERT(BINARY(16),HASHBYTES('SHA2_256',CONCAT(CONVERT(VARCHAR(36),@gClave),':',@Producto))));
            SELECT @Id=NULL,@Ok=0,@Mensaje=NULL;
            EXEC logistica.PA_ProgramacionProducto_Ins_Solicitar
                @nUsuarioId,@nUotId,@nAlmacenId,@Producto,@nEmpleadoId,@Cantidad,@cActividad,@cLugar,
                @dInicio,@dFin,@nArchivoId,@cObservacion,@ClaveLinea,@Id OUTPUT,@Ok OUTPUT,@Mensaje OUTPUT;
            IF ISNULL(@Ok,0)<>1 OR @Id IS NULL OR XACT_STATE()<>1
            BEGIN
                SET @Mensaje=COALESCE(@Mensaje,N'No se pudo registrar la solicitud.');
                THROW 51140,@Mensaje,1;
            END;
            UPDATE logistica.ProgramacionProducto
            SET solicitud_grupo=@gClave,solicitud_hash=@Hash,tipo_actividad=@cTipoActividad
            WHERE programacion_producto_id=@Id AND solicitud_grupo IS NULL;
            IF @@ROWCOUNT<>1 THROW 51140,N'La solicitud ya fue registrada.',1;
            IF @nSolicitudId IS NULL SET @nSolicitudId=@Id;
            DELETE FROM @Lineas WHERE productoId=@Producto;
        END;
        COMMIT TRANSACTION;
        SELECT @bResultado=1,@cMensaje=N'Solicitud registrada correctamente.';
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        SELECT @nSolicitudId=NULL,@bResultado=0;
        IF ERROR_NUMBER()<>51140 THROW;
        SET @cMensaje=ERROR_MESSAGE();
    END CATCH;
END;
GO
