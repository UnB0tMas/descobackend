-- Definición vigente de integracion.TR_ConsultaDocumento_OrigenFactiliza (origen V552__CTR_integracion.TR_ConsultaDocumento_OrigenFactiliza.sql).
IF OBJECT_ID(N'[integracion].[TR_ConsultaDocumento_OrigenFactiliza]') IS NOT NULL
BEGIN
    DROP TRIGGER [integracion].[TR_ConsultaDocumento_OrigenFactiliza];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del Trigger       : integracion.TR_ConsultaDocumento_OrigenFactiliza
' Descripción            : Valida la procedencia Factiliza de consultas de documentos.
' Aplicativo / Módulo    : DESCO / Integraciones
*******************************************************************************************************/
CREATE TRIGGER integracion.TR_ConsultaDocumento_OrigenFactiliza
ON integracion.ConsultaDocumento
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH FactilizaPersona AS
    (
        SELECT DISTINCT
            P.persona_id,
            P.nombres,
            P.apellido_paterno,
            P.apellido_materno,
            P.fecha_nacimiento,
            U.distrito_codigo,
            U.centro_poblado_id,
            U.referencia
        FROM inserted C
        JOIN org.Persona P
          ON P.documento_clave_desco COLLATE DATABASE_DEFAULT
       = C.clave_documento COLLATE DATABASE_DEFAULT
        LEFT JOIN geo.Ubicacion U
          ON U.ubicacion_id=P.ubicacion_id
        WHERE C.entidad_objetivo='PERSONA'
          AND C.proveedor='FACTILIZA'
          AND C.estado_consulta='EXITO'
          AND C.estado=1
    )
    INSERT integracion.IdentidadCampoOrigen
    (
        entidad_objetivo,
        entidad_id,
        campo,
        proveedor,
        estado
    )
    SELECT
        'PERSONA',
        P.persona_id,
        X.campo,
        'FACTILIZA',
        1
    FROM FactilizaPersona P
    CROSS APPLY
    (
        VALUES
          ('NOMBRES',CASE WHEN NULLIF(LTRIM(RTRIM(P.nombres)),N'') IS NOT NULL THEN 1 ELSE 0 END),
          ('APELLIDO_PATERNO',CASE WHEN NULLIF(LTRIM(RTRIM(P.apellido_paterno)),N'') IS NOT NULL THEN 1 ELSE 0 END),
          ('APELLIDO_MATERNO',CASE WHEN NULLIF(LTRIM(RTRIM(P.apellido_materno)),N'') IS NOT NULL THEN 1 ELSE 0 END),
          ('FECHA_NACIMIENTO',CASE WHEN P.fecha_nacimiento IS NOT NULL THEN 1 ELSE 0 END),
          ('GEOGRAFIA',CASE WHEN P.distrito_codigo IS NOT NULL THEN 1 ELSE 0 END),
          ('CENTRO_POBLADO',CASE WHEN P.centro_poblado_id IS NOT NULL THEN 1 ELSE 0 END),
          ('REFERENCIA',CASE WHEN NULLIF(LTRIM(RTRIM(P.referencia)),N'') IS NOT NULL THEN 1 ELSE 0 END)
    ) X(campo,tieneDato)
    WHERE X.tieneDato=1
      AND NOT EXISTS
      (
          SELECT 1
          FROM integracion.IdentidadCampoOrigen O
          WHERE O.entidad_objetivo='PERSONA'
            AND O.entidad_id=P.persona_id
            AND O.campo=X.campo
            AND O.proveedor='FACTILIZA'
      );
END;
GO
