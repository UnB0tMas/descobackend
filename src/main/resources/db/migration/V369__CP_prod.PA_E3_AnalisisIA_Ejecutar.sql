-- Definición vigente de prod.PA_E3_AnalisisIA_Ejecutar (origen V897__AP_prod.ComentarioAnalisisIA.sql).
IF OBJECT_ID(N'[prod].[PA_E3_AnalisisIA_Ejecutar]') IS NOT NULL
BEGIN
    DROP PROCEDURE [prod].[PA_E3_AnalisisIA_Ejecutar];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Autoriza, consulta y registra evaluaciones revisadas de una planta del ámbito vigente.
CREATE PROCEDURE [prod].[PA_E3_AnalisisIA_Ejecutar]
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
