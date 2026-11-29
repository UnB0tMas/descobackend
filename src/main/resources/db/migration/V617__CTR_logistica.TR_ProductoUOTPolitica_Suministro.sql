-- Definición vigente de logistica.TR_ProductoUOTPolitica_Suministro (origen V822__CTR_logistica.TR_ProductoUOTPolitica_Suministro.sql).
IF OBJECT_ID(N'[logistica].[TR_ProductoUOTPolitica_Suministro]') IS NOT NULL
BEGIN
    DROP TRIGGER [logistica].[TR_ProductoUOTPolitica_Suministro];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Proyecta la identidad comercial en la UOT sin transferir stock.
CREATE TRIGGER logistica.TR_ProductoUOTPolitica_Suministro
ON logistica.ProductoUOTPolitica
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT logistica.Suministro(uot_id,codigo,nombre,unidad_medida,estado,stock_minimo,producto_id,permite_salida_tecnica)
    SELECT I.uot_id,CONCAT('TMP-S-',REPLACE(CONVERT(VARCHAR(36),NEWID()),'-','')),
           LEFT(P.nombre,150),P.unidad_medida,1,0,P.producto_id,0
    FROM inserted I
    INNER JOIN logistica.Producto P ON P.producto_id=I.producto_id AND P.estado=1
    WHERE I.estado=1
      AND NOT EXISTS(SELECT 1 FROM logistica.Suministro S WITH (UPDLOCK,HOLDLOCK)
                     WHERE S.uot_id=I.uot_id AND S.producto_id=I.producto_id)
      AND NOT EXISTS(SELECT 1 FROM logistica.Suministro S WITH (UPDLOCK,HOLDLOCK)
                     WHERE S.uot_id=I.uot_id AND S.producto_id IS NULL AND S.estado=1
                       AND S.nombre=LEFT(P.nombre,150) AND S.unidad_medida=P.unidad_medida);
    UPDATE S SET codigo=logistica.FN_CodigoRecursoUOT(S.uot_id,S.nombre,S.suministro_id)
    FROM logistica.Suministro S
    INNER JOIN inserted I ON I.uot_id=S.uot_id AND I.producto_id=S.producto_id
    WHERE S.codigo LIKE 'TMP-S-%';
END;
GO
