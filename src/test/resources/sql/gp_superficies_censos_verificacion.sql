-- DESCO / Gestión productiva. Diagnóstico de solo lectura tras V844–V847.
-- Resultados esperados: cero filas en las consultas de infracciones.
SET NOCOUNT ON;
GO
IF OBJECT_ID(N'prod.PA_GP_Actividad_Ins_Registro', N'P') IS NULL
    THROW 51150, N'Falta el PA de altas productivas.', 1;
IF OBJECT_ID(N'prod.PA_GP_Censo_Ins_Registro', N'P') IS NULL
    THROW 51150, N'Falta el PA de censos versionados.', 1;
GO
-- Regresión de precisión y límites. No altera datos de DEV.
DECLARE @Casos TABLE (areaHa DECIMAL(10,4), esperadoM2 DECIMAL(18,2), ocupadoM2 DECIMAL(18,2), nuevoM2 DECIMAL(18,2), permitido BIT);
INSERT INTO @Casos (areaHa, esperadoM2, ocupadoM2, nuevoM2, permitido)
VALUES (0.0001, 1, 0, 1, 1),
       (0.0045, 45, 0, 45, 1),
       (0.0045, 45, 20, 25, 1),
       (0.0045, 45, 20, 25.01, 0),
       (0.0051, 51, 0, 52, 0),
       (0.0149, 149, 100, 49, 1),
       (1.2345, 12345, 10000, 2345, 1);
IF EXISTS (
    SELECT 1 FROM @Casos C
    WHERE CONVERT(DECIMAL(18,2), C.areaHa * 10000) <> C.esperadoM2
       OR CASE WHEN C.ocupadoM2 + C.nuevoM2 <= CONVERT(DECIMAL(18,2), C.areaHa * 10000)
               THEN 1 ELSE 0 END <> C.permitido
)
BEGIN
    THROW 51150, N'Error de precisión o capacidad de parcela.', 1;
END;
SELECT N'Conversión y límites correctos' AS resultado;
GO
-- Parcelas que actualmente exceden su metraje por la suma de actividades activas.
SELECT A.parcela_id AS parcelaId, P.nombre AS parcela, CONVERT(DECIMAL(18,2),P.area_ha * 10000) AS limiteM2,
       SUM(COALESCE(C.superficie_exacta_m2,C.superficie_aproximada_m2,0)) AS ocupadoM2
FROM prod.GPActividad A
JOIN prod.Parcela P ON P.parcela_id=A.parcela_id
OUTER APPLY (
    SELECT TOP (1) C.superficie_exacta_m2,C.superficie_aproximada_m2
    FROM prod.GPCenso C WHERE C.actividad_id=A.actividad_id
    ORDER BY C.fecha_registro DESC,C.censo_id DESC
) C
WHERE A.estado=1 AND A.estado_proceso='ACTIVA' AND P.estado=1
  AND A.rubro IN ('CULTIVO','CRIANZA')
GROUP BY A.parcela_id,P.nombre,P.area_ha
HAVING SUM(COALESCE(C.superficie_exacta_m2,C.superficie_aproximada_m2,0)) > CONVERT(DECIMAL(18,2),P.area_ha * 10000);
GO
-- Versiones con razas que superan la cantidad total exacta de animales.
SELECT C.censo_id,C.actividad_id,C.cantidad_exacta, SUM(R.cantidad_exacta) AS cantidadRazas
FROM prod.GPCenso C JOIN prod.GPCensoRaza R ON R.censo_id=C.censo_id
GROUP BY C.censo_id,C.actividad_id,C.cantidad_exacta
HAVING SUM(R.cantidad_exacta)>C.cantidad_exacta;
GO
-- Versiones con variedades que exceden la superficie declarada del cultivo.
SELECT C.censo_id,C.actividad_id,C.superficie_exacta_m2,SUM(V.superficie_m2) AS superficieVariedadesM2
FROM prod.GPCenso C JOIN prod.GPCensoVariedad V ON V.censo_id=C.censo_id
GROUP BY C.censo_id,C.actividad_id,C.superficie_exacta_m2
HAVING SUM(V.superficie_m2)>C.superficie_exacta_m2;
GO
