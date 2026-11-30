-- Secuencia utilizada por PA_Socio_Ins_Registro y PA_Socio_Upd_Registro.
-- Crear solo cuando falta; preservar los códigos históricos y una secuencia existente.
IF SCHEMA_ID(N'org') IS NULL OR OBJECT_ID(N'org.SocioAsociacion', N'U') IS NULL
BEGIN
    THROW 51660, N'No existe la estructura de socios requerida.', 1;
END;

IF OBJECT_ID(N'org.SQ_CodigoSocio') IS NOT NULL
   AND OBJECT_ID(N'org.SQ_CodigoSocio', N'SO') IS NULL
BEGIN
    THROW 51661, N'El nombre de la secuencia está ocupado por otro objeto.', 1;
END;

IF OBJECT_ID(N'org.SQ_CodigoSocio', N'SO') IS NULL
BEGIN
    DECLARE @nUltimoCodigo BIGINT;
    DECLARE @nInicio BIGINT;
    DECLARE @cSql NVARCHAR(MAX);

    SELECT @nUltimoCodigo = MAX(TRY_CONVERT(BIGINT, SUBSTRING(SA.codigo_socio, 5, 12)))
    FROM org.SocioAsociacion AS SA
    WHERE LEN(SA.codigo_socio) = 16
      AND LEFT(SA.codigo_socio, 4) = 'SOC-'
      AND SUBSTRING(SA.codigo_socio, 5, 12) NOT LIKE '%[^0-9]%';

    SET @nInicio = ISNULL(@nUltimoCodigo, 0) + 1;
    IF @nInicio > 999999999999
    BEGIN
        THROW 51662, N'Se agotó el espacio de códigos de socio de 12 dígitos.', 1;
    END;

    SET @cSql = N'CREATE SEQUENCE org.SQ_CodigoSocio AS BIGINT '
              + N'START WITH ' + CONVERT(NVARCHAR(20), @nInicio)
              + N' INCREMENT BY 1 MINVALUE 1 MAXVALUE 999999999999 NO CYCLE NO CACHE;';
    EXEC sys.sp_executesql @cSql;
END;
GO
