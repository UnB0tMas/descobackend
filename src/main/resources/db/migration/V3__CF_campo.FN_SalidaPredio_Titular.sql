-- Definición vigente de campo.FN_SalidaPredio_Titular (origen V853__CF_campo.FN_SalidaPredio_Titular.sql).
IF OBJECT_ID(N'[campo].[FN_SalidaPredio_Titular]') IS NOT NULL
BEGIN
    DROP FUNCTION [campo].[FN_SalidaPredio_Titular];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Identifica al titular principal vigente; admite titular único de registros anteriores.
CREATE FUNCTION campo.FN_SalidaPredio_Titular(@Predio BIGINT)
RETURNS BIGINT
AS
BEGIN
    DECLARE @Titular BIGINT, @Cantidad INT;
    SELECT @Titular=MAX(T.persona_id), @Cantidad=COUNT(DISTINCT T.persona_id)
    FROM prod.PredioTitularidad T
    WHERE T.predio_id=@Predio AND T.estado=1 AND T.fecha_hasta IS NULL
        AND T.fecha_desde<=CONVERT(DATE,SYSUTCDATETIME()) AND T.rol_titularidad='PRINCIPAL';
    IF @Cantidad=1 RETURN @Titular;
    IF @Cantidad>1 RETURN NULL;
    SELECT @Titular=MAX(T.persona_id), @Cantidad=COUNT(DISTINCT T.persona_id)
    FROM prod.PredioTitularidad T
    WHERE T.predio_id=@Predio AND T.estado=1 AND T.fecha_hasta IS NULL
        AND T.fecha_desde<=CONVERT(DATE,SYSUTCDATETIME());
    IF @Cantidad=1 RETURN @Titular;
    RETURN NULL;
END;
GO
