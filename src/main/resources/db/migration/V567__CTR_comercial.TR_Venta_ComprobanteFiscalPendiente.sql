-- Definición vigente de comercial.TR_Venta_ComprobanteFiscalPendiente (origen V632__CTR_comercial.TR_Venta_ComprobanteFiscalPendiente.sql).
IF OBJECT_ID(N'[comercial].[TR_Venta_ComprobanteFiscalPendiente]') IS NOT NULL
BEGIN
    DROP TRIGGER [comercial].[TR_Venta_ComprobanteFiscalPendiente];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE TRIGGER comercial.TR_Venta_ComprobanteFiscalPendiente
ON comercial.Venta
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT comercial.ComprobanteFiscalPendiente (venta_id, uot_id, estado_fiscal)
    SELECT I.venta_id, I.uot_id, 'PENDIENTE'
    FROM inserted I
    WHERE NOT EXISTS
    (
        SELECT 1 FROM comercial.ComprobanteFiscalPendiente CF WITH (UPDLOCK, HOLDLOCK)
        WHERE CF.venta_id = I.venta_id
    );
END;
GO
