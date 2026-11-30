-- Adjuntos persistentes de comentarios de planta (manual e IA).
CREATE TABLE prod.PlantaComentarioArchivoE3 (
    comentario_id BIGINT NOT NULL,
    archivo_id BIGINT NOT NULL,
    orden INT NOT NULL,
    CONSTRAINT PK_PlantaComentarioArchivoE3 PRIMARY KEY (comentario_id, archivo_id),
    CONSTRAINT UQ_PlantaComentarioArchivoE3_Orden UNIQUE (comentario_id, orden),
    CONSTRAINT FK_PlantaComentarioArchivoE3_Comentario FOREIGN KEY (comentario_id) REFERENCES prod.PlantaComentarioE3(comentario_id),
    CONSTRAINT FK_PlantaComentarioArchivoE3_Archivo FOREIGN KEY (archivo_id) REFERENCES archivo.Archivo(archivo_id),
    CONSTRAINT CK_PlantaComentarioArchivoE3_Orden CHECK (orden BETWEEN 1 AND 5)
);
CREATE INDEX IX_PlantaComentarioArchivoE3_Archivo ON prod.PlantaComentarioArchivoE3(archivo_id);
GO
-- Solo se invoca dentro de la transacción de registro ya autorizada.
CREATE OR ALTER PROCEDURE prod.PA_E3_ComentarioArchivo_Ins_Vinculos
 @cJson NVARCHAR(MAX), @usuario BIGINT, @planta BIGINT, @comentarioId BIGINT, @soloImagen BIT
AS
BEGIN
 SET NOCOUNT ON;
 IF @@TRANCOUNT=0 THROW 51244,N'La operación requiere una transacción.',1;
 DECLARE @lista NVARCHAR(MAX)=JSON_QUERY(@cJson,'$.datos.archivoIds');
 IF @lista IS NULL OR NOT EXISTS (SELECT 1 FROM OPENJSON(@lista))
 BEGIN
  IF @soloImagen=1 THROW 51244,N'Adjunte una imagen del análisis.',1;
  RETURN;
 END;
 IF LEFT(LTRIM(@lista),1)<>'[' THROW 51244,N'Adjuntos no válidos.',1;
 IF (SELECT COUNT(1) FROM OPENJSON(@lista))>5
   THROW 51244,N'Puede adjuntar hasta cinco archivos.',1;
 IF EXISTS (SELECT 1 FROM OPENJSON(@lista) J WHERE J.[type]<>2 OR TRY_CONVERT(BIGINT,J.value) IS NULL OR TRY_CONVERT(BIGINT,J.value)<=0)
   THROW 51244,N'Adjuntos no válidos.',1;
 IF EXISTS (SELECT TRY_CONVERT(BIGINT,J.value) FROM OPENJSON(@lista) J GROUP BY TRY_CONVERT(BIGINT,J.value) HAVING COUNT(1)>1)
   THROW 51244,N'No duplique archivos.',1;
 DECLARE @predio BIGINT,@uot BIGINT;
 SELECT @predio=predio_id,@uot=uot_id FROM prod.PlantaPaltaE3 WHERE planta_id=@planta;
 IF NOT EXISTS (SELECT 1 FROM prod.PlantaComentarioE3 WHERE comentario_id=@comentarioId AND planta_id=@planta AND usuario_id=@usuario)
   THROW 51244,N'Comentario no válido.',1;
 IF EXISTS (SELECT 1 FROM OPENJSON(@lista) J
   WHERE NOT EXISTS (SELECT 1 FROM archivo.Archivo A WITH (UPDLOCK,HOLDLOCK)
    WHERE A.archivo_id=TRY_CONVERT(BIGINT,J.value) AND A.estado=1 AND A.uot_id=@uot AND A.usuario_id=@usuario
      AND A.proveedor_almacenamiento='LOCAL' AND A.tamano_bytes BETWEEN 1 AND 6291456
      AND (@soloImagen=0 OR A.mime_type IN ('image/jpeg','image/png','image/webp'))
      AND EXISTS (SELECT 1 FROM archivo.ArchivoVinculo V WHERE V.archivo_id=A.archivo_id AND V.predio_id=@predio AND V.estado=1)))
   THROW 51244,N'Uno de los archivos no está disponible en este predio.',1;
 INSERT INTO prod.PlantaComentarioArchivoE3(comentario_id,archivo_id,orden)
 SELECT @comentarioId,TRY_CONVERT(BIGINT,J.value),CONVERT(INT,J.[key])+1 FROM OPENJSON(@lista) J;
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : prod.PA_E3_Comentario_Ins_Registro
' Descripción            : Registra la información de e3 comentario.
' Aplicativo / Módulo    : DESCO / prod
*******************************************************************************************************/
CREATE OR ALTER PROCEDURE prod.PA_E3_Comentario_Ins_Registro
 @cJson NVARCHAR(MAX), @cDatos NVARCHAR(MAX) OUTPUT, @bResultado BIT OUTPUT,
 @cMensaje NVARCHAR(300) OUTPUT,@cCodigoRespuesta VARCHAR(60) OUTPUT,@nHttpRespuesta SMALLINT OUTPUT
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 SELECT @cDatos=NULL,@bResultado=0,@cMensaje=N'No fue posible completar la operación.',@cCodigoRespuesta='E3_ERROR',@nHttpRespuesta=400;
 DECLARE @usuario BIGINT,@planta BIGINT,@episodio BIGINT,@now DATETIME2(0)=SYSUTCDATETIME();
 BEGIN TRY
 EXEC prod.PA_E3_Sel_ValidarContexto @cJson,'APAPPSS_PREDIOS_EDITAR',@usuario OUTPUT,@planta OUTPUT,@episodio OUTPUT;
 DECLARE @clave UNIQUEIDENTIFIER=TRY_CONVERT(UNIQUEIDENTIFIER,JSON_VALUE(@cJson,'$.contexto.claveIdempotencia')),
   @hash VARBINARY(32),@anterior VARBINARY(32),@previo NVARCHAR(MAX);
 IF @clave IS NULL THROW 51216,N'Falta la clave de la operación.',1;
 SET @hash=HASHBYTES('SHA2_256',CONCAT('PA_E3_Comentario_Ins_Registro',N'|',JSON_QUERY(@cJson,'$.filtros'),N'|',JSON_QUERY(@cJson,'$.datos')));
 BEGIN TRANSACTION;
 SELECT @anterior=hash_peticion,@previo=respuesta FROM prod.PlantaSolicitudE3 WITH(UPDLOCK,HOLDLOCK)
 WHERE usuario_id=@usuario AND accion='E3_Comentario_Ins_Registro' AND clave=@clave;
 IF @anterior IS NOT NULL
 BEGIN
  IF @anterior<>@hash THROW 51217,N'La operación ya fue utilizada con otros datos.',1;
  SELECT @cDatos=@previo,@bResultado=1,@cMensaje=N'Operación previamente registrada.',@cCodigoRespuesta='E3_OK',@nHttpRespuesta=200;
  COMMIT TRANSACTION;RETURN;
 END;

 DECLARE @comentario NVARCHAR(1500)=NULLIF(LTRIM(RTRIM(JSON_VALUE(@cJson,'$.datos.comentario'))),N''),@id BIGINT;
 IF @comentario IS NULL THROW 51223,N'Escriba un comentario.',1;
 IF EXISTS(SELECT 1 FROM prod.PlantaPaltaE3 WITH(UPDLOCK,HOLDLOCK) WHERE planta_id=@planta AND estado_actual IN('MUERTA','ELIMINADA'))
  THROW 51224,N'La planta eliminada solo admite consultas.',1;
 INSERT INTO prod.PlantaComentarioE3(planta_id,comentario,usuario_id) VALUES(@planta,@comentario,@usuario);
 SET @id=CONVERT(BIGINT,SCOPE_IDENTITY());
 EXEC prod.PA_E3_ComentarioArchivo_Ins_Vinculos @cJson,@usuario,@planta,@id,0;
 INSERT INTO prod.PlantaEventoE3(planta_id,tipo,observacion,usuario_id,fecha_hecho)
 VALUES(@planta,'COMENTARIO',LEFT(@comentario,1000),@usuario,@now);
 SET @cDatos=(SELECT @id comentarioId FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);

 SELECT @bResultado=1,@cMensaje=N'Operación realizada.',@cCodigoRespuesta='E3_OK',@nHttpRespuesta=200;
 INSERT INTO prod.PlantaSolicitudE3(usuario_id,accion,clave,hash_peticion,respuesta)
 VALUES(@usuario,'E3_Comentario_Ins_Registro',@clave,@hash,COALESCE(@cDatos,N'{}'));
 COMMIT TRANSACTION;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
  SELECT @bResultado=0,@cDatos=NULL,@nHttpRespuesta=CASE WHEN ERROR_NUMBER() BETWEEN 51200 AND 51299 THEN 400 ELSE 503 END,
    @cCodigoRespuesta='E3_ERROR',
    @cMensaje=CASE WHEN ERROR_NUMBER() BETWEEN 51200 AND 51299 THEN ERROR_MESSAGE() ELSE N'No se pudo completar la operación.' END;
 END CATCH;
END;
GO

SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Autoriza, consulta y registra evaluaciones revisadas de una planta del ámbito vigente.
CREATE OR ALTER PROCEDURE [prod].[PA_E3_AnalisisIA_Ejecutar]
    @cJson NVARCHAR(MAX), @cDatos NVARCHAR(MAX) OUTPUT, @bResultado BIT OUTPUT,
    @cMensaje NVARCHAR(300) OUTPUT, @cCodigoRespuesta VARCHAR(60) OUTPUT, @nHttpRespuesta SMALLINT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT @cDatos = NULL, @bResultado = 0, @cMensaje = N'No se pudo completar la operación.',
           @cCodigoRespuesta = 'IA_ERROR', @nHttpRespuesta = 400;
    DECLARE @accion VARCHAR(20) = JSON_VALUE(@cJson, '$.datos.accion'),
            @permiso VARCHAR(60), @usuario BIGINT, @planta BIGINT, @episodio BIGINT;
    BEGIN TRY
        IF @accion IS NULL OR @accion NOT IN ('AUTORIZAR','LISTAR','REGISTRAR')
            THROW 51220, N'Operación no válida.', 1;
        SET @permiso = CASE WHEN @accion = 'LISTAR' THEN 'APAPPSS_PREDIOS_VER' ELSE 'APAPPSS_PREDIOS_EDITAR' END;
        EXEC prod.PA_E3_Sel_ValidarContexto @cJson, @permiso, @usuario OUTPUT, @planta OUTPUT, @episodio OUTPUT;
        IF @accion = 'AUTORIZAR'
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM prod.PlantaPaltaE3 WHERE planta_id = @planta AND activo = 1
                AND estado_actual NOT IN ('MUERTA','ELIMINADA'))
                THROW 51219, N'La planta solo admite consultas.', 1;
            SET @cDatos = N'{}';
        END
        ELSE IF @accion = 'LISTAR'
        BEGIN
            SET @cDatos = (SELECT JSON_QUERY((SELECT TOP (50) A.analisis_id AS analisisId,
                A.modo AS modo, A.resultado AS resultado, A.usuario_id AS usuarioId,
                CONVERT(VARCHAR(19), A.fecha_registro, 126) + 'Z' AS fechaRegistro
                FROM prod.PlantaAnalisisIA A
                WHERE A.planta_id = @planta ORDER BY A.fecha_registro DESC, A.analisis_id DESC
                FOR JSON PATH)) AS items FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
        END
        ELSE
        BEGIN
            DECLARE @id NVARCHAR(128), @modo VARCHAR(12), @informe NVARCHAR(MAX), @resultado NVARCHAR(MAX),
                    @hash VARBINARY(32), @previo VARBINARY(32), @plantaPrevia BIGINT, @usuarioPrevio BIGINT;
            SELECT @id = D.analisisId, @modo = D.modo, @informe = D.informe, @resultado = D.resultado
            FROM OPENJSON(@cJson, '$.datos') WITH (analisisId NVARCHAR(128), modo VARCHAR(12),
                informe NVARCHAR(MAX) AS JSON, resultado NVARCHAR(MAX)) D;
            IF @id IS NULL OR LEN(@id) <> 32 OR @id COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9a-f]%'
                OR @modo IS NULL OR @modo NOT IN ('general','hojas','tallos','frutos')
                OR ISNULL(ISJSON(@informe),0) <> 1 OR DATALENGTH(@informe) > 2000000
                OR ISNULL(JSON_VALUE(@informe,'$.modo'),'') <> @modo
                OR ISNULL(TRY_CONVERT(INT,JSON_VALUE(@informe,'$.resumen.fotogramas_autorizados')),0) < 1
                OR NULLIF(TRIM(@resultado),N'') IS NULL OR DATALENGTH(@resultado) > 24000
                THROW 51220, N'Revise el resultado antes de guardar.', 1;
            IF TRY_CONVERT(UNIQUEIDENTIFIER, JSON_VALUE(@cJson, '$.contexto.claveIdempotencia')) IS NULL
                THROW 51220, N'No se pudo identificar la solicitud.', 1;
            SET @hash = HASHBYTES('SHA2_256', CONCAT(CONVERT(NVARCHAR(MAX),@modo),N'|',@informe,N'|',@resultado));
            -- Mantener el hash histórico para solicitudes sin adjuntos.
            DECLARE @archivos NVARCHAR(MAX)=JSON_QUERY(@cJson,'$.datos.archivoIds');
            IF EXISTS (SELECT 1 FROM OPENJSON(@archivos))
                SET @hash=HASHBYTES('SHA2_256',CONCAT(CONVERT(NVARCHAR(MAX),@modo),N'|',@informe,N'|',@resultado,N'|',@archivos));
            BEGIN TRANSACTION;
            IF NOT EXISTS (SELECT 1 FROM prod.PlantaPaltaE3 WITH (UPDLOCK,HOLDLOCK)
                WHERE planta_id = @planta AND activo = 1 AND estado_actual NOT IN ('MUERTA','ELIMINADA'))
                THROW 51219, N'La planta solo admite consultas.', 1;
            SELECT @previo = hash_peticion, @plantaPrevia = planta_id, @usuarioPrevio = usuario_id
            FROM prod.PlantaAnalisisIA WITH (UPDLOCK,HOLDLOCK) WHERE analisis_id = @id;
            IF @previo IS NOT NULL
            BEGIN
                IF @previo <> @hash OR @plantaPrevia <> @planta OR @usuarioPrevio <> @usuario
                    THROW 51217, N'El análisis ya fue registrado.', 1;
            END
            ELSE
            BEGIN
                INSERT INTO prod.PlantaAnalisisIA
                    (analisis_id, planta_id, usuario_id, modo, informe, resultado, hash_peticion, correlacion_id, clave_idempotencia)
                VALUES (@id, @planta, @usuario, @modo, @informe, @resultado, @hash,
                    TRY_CONVERT(UNIQUEIDENTIFIER, JSON_VALUE(@cJson, '$.contexto.correlacionId')),
                    TRY_CONVERT(UNIQUEIDENTIFIER, JSON_VALUE(@cJson, '$.contexto.claveIdempotencia')));
            END;
            -- El comentario pertenece al registro existente de la planta. No se
            -- confía en un usuario, fecha o modo proporcionado por Angular.
            -- La misma transacción y el bloqueo de la planta protegen el reintento.
            IF NOT EXISTS (SELECT 1 FROM prod.PlantaComentarioE3 WITH (UPDLOCK,HOLDLOCK)
                WHERE analisis_ia_id = @id)
            BEGIN
                INSERT INTO prod.PlantaComentarioE3
                    (planta_id, comentario, usuario_id, creado_en, analisis_ia_id)
                SELECT A.planta_id, A.resultado, A.usuario_id, A.fecha_registro, A.analisis_id
                FROM prod.PlantaAnalisisIA A WHERE A.analisis_id = @id;

                DECLARE @comentarioId BIGINT=CONVERT(BIGINT,SCOPE_IDENTITY());
                EXEC prod.PA_E3_ComentarioArchivo_Ins_Vinculos @cJson,@usuario,@planta,@comentarioId,1;

                INSERT INTO prod.PlantaEventoE3
                    (planta_id, tipo, observacion, usuario_id, fecha_hecho, correlacion_id)
                SELECT A.planta_id, 'COMENTARIO', LEFT(A.resultado,1000), A.usuario_id,
                    A.fecha_registro, A.correlacion_id
                FROM prod.PlantaAnalisisIA A WHERE A.analisis_id = @id;
            END;
            SET @cDatos = (SELECT @id AS analisisId FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            COMMIT TRANSACTION;
        END;
        SELECT @bResultado = 1, @cMensaje = N'Operación realizada.', @cCodigoRespuesta = 'IA_OK', @nHttpRespuesta = 200;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        SELECT @cDatos = NULL, @bResultado = 0,
            @nHttpRespuesta = CASE WHEN ERROR_NUMBER() IN (51211,51212,51213,51218) THEN 403
                WHEN ERROR_NUMBER() = 51217 THEN 409 WHEN ERROR_NUMBER() BETWEEN 51200 AND 51299 THEN 400 ELSE 503 END,
            @cCodigoRespuesta = 'IA_ERROR',
            @cMensaje = CASE WHEN ERROR_NUMBER() BETWEEN 51200 AND 51299 THEN ERROR_MESSAGE() ELSE N'No se pudo completar la operación.' END;
        IF ERROR_NUMBER() NOT BETWEEN 51200 AND 51299 THROW;
    END CATCH;
END;
GO

SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : prod.PA_E3_Comentario_Sel_Listado
' Descripción            : Consulta información de E3 Comentario (listado).
' Aplicativo / Módulo    : DESCO / prod
*******************************************************************************************************/
CREATE OR ALTER PROCEDURE prod.PA_E3_Comentario_Sel_Listado
 @cJson NVARCHAR(MAX), @cDatos NVARCHAR(MAX) OUTPUT, @bResultado BIT OUTPUT,
 @cMensaje NVARCHAR(300) OUTPUT,@cCodigoRespuesta VARCHAR(60) OUTPUT,@nHttpRespuesta SMALLINT OUTPUT
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 SELECT @cDatos=NULL,@bResultado=0,@cMensaje=N'No fue posible completar la operación.',@cCodigoRespuesta='E3_ERROR',@nHttpRespuesta=400;
 DECLARE @usuario BIGINT,@planta BIGINT,@episodio BIGINT,@now DATETIME2(0)=SYSUTCDATETIME();
 BEGIN TRY
 EXEC prod.PA_E3_Sel_ValidarContexto @cJson,'APAPPSS_PREDIOS_VER',@usuario OUTPUT,@planta OUTPUT,@episodio OUTPUT;

 SET @cDatos=(SELECT JSON_QUERY((SELECT C.comentario_id comentarioId,C.comentario,C.usuario_id usuarioId,
  seg.FN_Usuario_NombreCompleto(U.usuario_id) usuarioNombre,CONVERT(VARCHAR(19),C.creado_en,126)+'Z' fechaHora,
  CASE WHEN C.analisis_ia_id IS NULL THEN 'MANUAL' ELSE 'IA' END origen,
  A.modo modoAnalisis,
  JSON_QUERY((SELECT F.archivo_id archivoId,F.nombre_original nombre,F.mime_type mimeType,F.tamano_bytes tamanoBytes
    FROM prod.PlantaComentarioArchivoE3 CA
    JOIN archivo.Archivo F ON F.archivo_id=CA.archivo_id AND F.estado=1
    WHERE CA.comentario_id=C.comentario_id ORDER BY CA.orden FOR JSON PATH)) archivos
  FROM prod.PlantaComentarioE3 C
  LEFT JOIN seg.Usuario U ON U.usuario_id=C.usuario_id
  LEFT JOIN prod.PlantaAnalisisIA A ON A.analisis_id=C.analisis_ia_id AND A.planta_id=C.planta_id
  WHERE C.planta_id=@planta ORDER BY C.creado_en DESC,C.comentario_id DESC FOR JSON PATH)) items
  FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);

 SELECT @bResultado=1,@cMensaje=N'Operación realizada.',@cCodigoRespuesta='E3_OK',@nHttpRespuesta=200;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
  SELECT @bResultado=0,@cDatos=NULL,@nHttpRespuesta=CASE WHEN ERROR_NUMBER() BETWEEN 51200 AND 51299 THEN 400 ELSE 503 END,
    @cCodigoRespuesta='E3_ERROR',
    @cMensaje=CASE WHEN ERROR_NUMBER() BETWEEN 51200 AND 51299 THEN ERROR_MESSAGE() ELSE N'No se pudo completar la operación.' END;
 END CATCH;
END;
GO

-- Los adjuntos son parte de la evidencia histórica; impedir su retiro lógico.
CREATE OR ALTER TRIGGER archivo.TR_Archivo_ComentarioE3_Protegido ON archivo.Archivo
AFTER UPDATE
AS
BEGIN
 SET NOCOUNT ON;
 IF UPDATE(estado) AND EXISTS (SELECT 1 FROM inserted I JOIN deleted D ON D.archivo_id=I.archivo_id
   JOIN prod.PlantaComentarioArchivoE3 C ON C.archivo_id=I.archivo_id WHERE D.estado=1 AND I.estado=0)
   THROW 51244,N'El archivo pertenece a un comentario registrado.',1;
END;
GO
