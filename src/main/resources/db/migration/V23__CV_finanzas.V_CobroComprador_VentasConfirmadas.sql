-- Definición vigente de finanzas.V_CobroComprador_VentasConfirmadas (origen V882__CV_finanzas.V_CobroComprador_VentasConfirmadas.sql).
IF OBJECT_ID(N'[finanzas].[V_CobroComprador_VentasConfirmadas]') IS NOT NULL
BEGIN
    DROP VIEW [finanzas].[V_CobroComprador_VentasConfirmadas];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Ventas confirmadas únicas, con moneda y ámbito del cobro.
-- Las recepciones por campaña se valorizan en soles; no pertenecen a un operativo.
CREATE VIEW finanzas.V_CobroComprador_VentasConfirmadas
AS
    SELECT V.campaniaId,
           CONVERT(BIGINT, NULL) AS operativoId,
           CONVERT(CHAR(3), 'PEN') AS moneda,
           V.importe
    FROM finanzas.V_E5_VentasConfirmadas V
    WHERE V.origen = 'CAMPANIA'
    UNION ALL
    SELECT V.campaniaId,
           OS.operativo_venta_id AS operativoId,
           P.moneda,
           V.importe
    FROM finanzas.V_E5_VentasConfirmadas V
    JOIN comercial.EntregaDetalle D ON D.entrega_detalle_id = V.entrega_detalle_id
    JOIN comercial.EntregaSocio E ON E.entrega_socio_id = D.entrega_socio_id
    JOIN comercial.OperativoSocio OS ON OS.operativo_socio_id = E.operativo_socio_id
    LEFT JOIN comercial.PrecioComercial P ON P.precio_comercial_id = D.precio_comercial_id
    WHERE V.origen = 'OPERATIVO';
GO
