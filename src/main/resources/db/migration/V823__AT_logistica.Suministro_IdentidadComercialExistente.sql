-- Incorpora al listado los productos ya configurados en cada UOT.
INSERT logistica.Suministro(uot_id,codigo,nombre,unidad_medida,estado,stock_minimo,producto_id,permite_salida_tecnica)
SELECT PU.uot_id,CONCAT('TMP-S-',REPLACE(CONVERT(VARCHAR(36),NEWID()),'-','')),
       LEFT(P.nombre,150),P.unidad_medida,1,0,P.producto_id,0
FROM org.UOT PU
CROSS JOIN logistica.Producto P
WHERE PU.estado=1 AND P.estado=1
  AND (P.permite_venta=1 OR EXISTS(SELECT 1 FROM logistica.ProductoUOTPolitica PO
       WHERE PO.uot_id=PU.uot_id AND PO.producto_id=P.producto_id AND PO.estado=1))
  AND NOT EXISTS(SELECT 1 FROM logistica.Suministro S
                 WHERE S.uot_id=PU.uot_id AND S.producto_id=P.producto_id)
  AND NOT EXISTS(SELECT 1 FROM logistica.Suministro S
                 WHERE S.uot_id=PU.uot_id AND S.producto_id IS NULL AND S.estado=1
                   AND S.nombre=LEFT(P.nombre,150) AND S.unidad_medida=P.unidad_medida);
UPDATE logistica.Suministro
SET codigo=logistica.FN_CodigoRecursoUOT(uot_id,nombre,suministro_id)
WHERE codigo LIKE 'TMP-S-%';
GO
