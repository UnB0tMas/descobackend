-- Definición vigente de geo.PA_Provincia_Sel_PorDepartamento (origen V216__CP_geo.PA_Provincia_Sel_PorDepartamento.sql).
IF OBJECT_ID(N'[geo].[PA_Provincia_Sel_PorDepartamento]') IS NOT NULL
BEGIN
    DROP PROCEDURE [geo].[PA_Provincia_Sel_PorDepartamento];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del PA            : geo.PA_Provincia_Sel_PorDepartamento
' Descripción            : Lista las provincias de un departamento.
' Aplicativo / Módulo    : DESCO / Geografía
*******************************************************************************************************/
CREATE PROCEDURE [geo].[PA_Provincia_Sel_PorDepartamento]
(
    @cJson NVARCHAR(MAX),
    @bResultado BIT=NULL OUTPUT,
    @cMensaje NVARCHAR(300)=NULL OUTPUT,
    @cCodigoRespuesta VARCHAR(60)=NULL OUTPUT,
    @nHttpRespuesta SMALLINT=NULL OUTPUT
)
AS
BEGIN
    SET @cMensaje=NULL; SET @cCodigoRespuesta=NULL; SET @nHttpRespuesta=NULL;

    /* Respuesta explícita; mensajes públicos aprobados. */
    SET NOCOUNT ON;
    DECLARE @__DbTranEntrada INT = @@TRANCOUNT,
            @__DbTranAbierta BIT = 0,
            @__DbSavepoint VARCHAR(32) = REPLACE(CONVERT(VARCHAR(36),NEWID()),'-',''),
            @__DbMensaje NVARCHAR(300),
            @__DbError BIT = 0;

    SET @bResultado=0;
BEGIN TRY

    SET NOCOUNT ON;

    ------------------------------------------------------------
    -- 1. VARIABLES
    ------------------------------------------------------------
    DECLARE @cDepartamentoCodigo CHAR(2);

    ------------------------------------------------------------
    -- 2. VALIDAR JSON
    ------------------------------------------------------------
    IF @cJson IS NULL
       OR ISJSON(@cJson) <> 1
    BEGIN
        THROW 50001, 'El JSON enviado no es válido.', 1;
    END;

    ------------------------------------------------------------
    -- 3. OBTENER PARÁMETROS DEL JSON
    ------------------------------------------------------------
    SELECT
        @cDepartamentoCodigo =
            NULLIF(LTRIM(RTRIM(departamentoCodigo)), '')
    FROM OPENJSON(@cJson)
    WITH
    (
        departamentoCodigo CHAR(2) '$.departamentoCodigo'
    );

    ------------------------------------------------------------
    -- 4. VALIDAR PARÁMETRO
    ------------------------------------------------------------
    IF @cDepartamentoCodigo IS NULL
    BEGIN
        THROW 50002, 'El código de departamento es obligatorio.', 1;
    END;

    ------------------------------------------------------------
    -- 5. VALIDAR DEPARTAMENTO
    ------------------------------------------------------------
    IF NOT EXISTS
    (
        SELECT 1
        FROM [geo].[Departamento] D
        WHERE D.departamento_codigo = @cDepartamentoCodigo
          AND D.estado = 1
    )
    BEGIN
        THROW 50003, 'El departamento no existe o se encuentra inactivo.', 1;
    END;

    ------------------------------------------------------------
    -- 6. LISTAR PROVINCIAS
    ------------------------------------------------------------
    SELECT
        P.provincia_codigo AS provinciaCodigo,
        P.nombre AS provinciaNombre
    FROM [geo].[Provincia] P
    WHERE P.departamento_codigo = @cDepartamentoCodigo
      AND P.estado = 1
    ORDER BY
        P.nombre;

    END TRY
    BEGIN CATCH

        SET @__DbError = 1;
BEGIN
    IF @__DbTranAbierta = 1
    BEGIN
        IF @__DbTranEntrada = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        ELSE IF @__DbTranEntrada > 0 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION @__DbSavepoint;
        SET @__DbTranAbierta = 0;
    END;
END;
EXEC [config].[PA_Respuesta_ResolverError]
    @cProcedimiento = N'geo.PA_Provincia_Sel_PorDepartamento',
    @cMensaje = @__DbMensaje OUTPUT,
    @cJson = @cJson,
    @bMensajePublicoGenerico = 0;
SET @bResultado=0; SET @cMensaje=@__DbMensaje;
    END CATCH;

__DESCO_Salida:
BEGIN TRY

IF @__DbTranAbierta = 1
BEGIN
BEGIN
    IF @__DbTranAbierta = 1
    BEGIN
        IF @__DbTranEntrada = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        ELSE IF @__DbTranEntrada > 0 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION @__DbSavepoint;
        SET @__DbTranAbierta = 0;
    END;
END;
END;

END TRY
BEGIN CATCH

        SET @__DbError = 1;
BEGIN
    IF @__DbTranAbierta = 1
    BEGIN
        IF @__DbTranEntrada = 0 AND XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        ELSE IF @__DbTranEntrada > 0 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION @__DbSavepoint;
        SET @__DbTranAbierta = 0;
    END;
END;
EXEC [config].[PA_Respuesta_ResolverError]
    @cProcedimiento = N'geo.PA_Provincia_Sel_PorDepartamento',
    @cMensaje = @__DbMensaje OUTPUT,
    @cJson = @cJson,
    @bMensajePublicoGenerico = 0;
SET @bResultado=0; SET @cMensaje=@__DbMensaje;
END CATCH;
SET @bResultado=CASE WHEN @__DbError=0 THEN 1 ELSE 0 END;
SET @bResultado=ISNULL(@bResultado,0);
SELECT @cMensaje=R.mensaje,@cCodigoRespuesta=R.codigo,@nHttpRespuesta=R.http_sugerido
FROM config.FN_RespuestaUsuario(N'geo.PA_Provincia_Sel_PorDepartamento',@bResultado,@cMensaje) R;
IF @bResultado=0 AND @@NESTLEVEL>1 THROW 51000,@cMensaje,1;
IF @bResultado=1 RETURN 0;
RETURN 1;
END;
GO
