-- QA de persistencia (solo lectura). Ejecutar tras registrar un comentario manual y un análisis IA.
DECLARE @plantaId BIGINT=NULL; -- Completar para limitar a una planta.
SELECT C.comentario_id,C.planta_id,C.analisis_ia_id,C.creado_en,
 COUNT(CA.archivo_id) total_adjuntos
FROM prod.PlantaComentarioE3 C
LEFT JOIN prod.PlantaComentarioArchivoE3 CA ON CA.comentario_id=C.comentario_id
WHERE @plantaId IS NULL OR C.planta_id=@plantaId
GROUP BY C.comentario_id,C.planta_id,C.analisis_ia_id,C.creado_en
ORDER BY C.creado_en DESC,C.comentario_id DESC;
SELECT CA.comentario_id,CA.orden,A.archivo_id,A.nombre_original,A.mime_type,A.tamano_bytes,A.estado
FROM prod.PlantaComentarioArchivoE3 CA
JOIN prod.PlantaComentarioE3 C ON C.comentario_id=CA.comentario_id
JOIN archivo.Archivo A ON A.archivo_id=CA.archivo_id
WHERE @plantaId IS NULL OR C.planta_id=@plantaId
ORDER BY CA.comentario_id DESC,CA.orden;
-- Esperado: 0 filas. Detecta referencias cruzadas o archivos retirados.
SELECT CA.comentario_id,CA.archivo_id
FROM prod.PlantaComentarioArchivoE3 CA
JOIN prod.PlantaComentarioE3 C ON C.comentario_id=CA.comentario_id
JOIN prod.PlantaPaltaE3 P ON P.planta_id=C.planta_id
JOIN archivo.Archivo A ON A.archivo_id=CA.archivo_id
WHERE (@plantaId IS NULL OR P.planta_id=@plantaId) AND
 (A.estado<>1 OR A.uot_id<>P.uot_id OR A.usuario_id<>C.usuario_id
 OR NOT EXISTS(SELECT 1 FROM archivo.ArchivoVinculo V WHERE V.archivo_id=A.archivo_id AND V.predio_id=P.predio_id AND V.estado=1));
