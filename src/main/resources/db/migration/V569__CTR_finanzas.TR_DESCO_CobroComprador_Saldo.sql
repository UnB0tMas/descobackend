-- Definición vigente de finanzas.TR_DESCO_CobroComprador_Saldo (origen V886__ATR_finanzas.TR_DESCO_CobroComprador_Saldo.sql).
IF OBJECT_ID(N'[finanzas].[TR_DESCO_CobroComprador_Saldo]') IS NOT NULL
BEGIN
    DROP TRIGGER [finanzas].[TR_DESCO_CobroComprador_Saldo];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del Trigger       : finanzas.TR_DESCO_CobroComprador_Saldo
' Descripción            : Valida saldos vinculados a cobros de compradores.
' Aplicativo / Módulo    : DESCO / Finanzas
*******************************************************************************************************/
CREATE TRIGGER finanzas.TR_DESCO_CobroComprador_Saldo
ON finanzas.CobroComprador AFTER INSERT,UPDATE,DELETE AS
BEGIN
 IF ROWCOUNT_BIG()=0 RETURN;
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM deleted D LEFT JOIN inserted I ON I.cobro_comprador_id=D.cobro_comprador_id WHERE I.cobro_comprador_id IS NULL)
  THROW 51100,N'DESCO_MOVIMIENTO_INMUTABLE',1;
 IF EXISTS(SELECT 1 FROM inserted I JOIN deleted D ON D.cobro_comprador_id=I.cobro_comprador_id
  WHERE I.campania_venta_id<>D.campania_venta_id OR ISNULL(I.operativo_venta_id,0)<>ISNULL(D.operativo_venta_id,0)
  OR I.importe<>D.importe OR I.moneda<>D.moneda OR I.medio_pago<>D.medio_pago
  OR ISNULL(I.numero_operacion,'')<>ISNULL(D.numero_operacion,'') OR I.estado<>D.estado
  OR (I.estado_proceso<>D.estado_proceso AND NOT
    ((D.estado_proceso='REGISTRADO' AND I.estado_proceso IN('CONFIRMADO','ANULADO')) OR (D.estado_proceso='CONFIRMADO' AND I.estado_proceso='ANULADO'))))
  THROW 51100,N'DESCO_MOVIMIENTO_INMUTABLE',1;
 DECLARE @lock BIGINT;
 SELECT @lock=C.campania_venta_id FROM comercial.CampaniaVenta C WITH(UPDLOCK,HOLDLOCK)
 WHERE EXISTS(SELECT 1 FROM inserted I WHERE I.campania_venta_id=C.campania_venta_id);
 IF EXISTS(SELECT 1 FROM inserted I WHERE I.operativo_venta_id IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM comercial.OperativoVenta O WHERE O.operativo_venta_id=I.operativo_venta_id AND O.campania_venta_id=I.campania_venta_id))
  THROW 51000,N'El operativo no corresponde a la campaña.',1;
 -- Una sola fuente de ventas, sin duplicar recepciones y entregas antiguas.
 IF EXISTS (
     SELECT 1
     FROM inserted I
     JOIN finanzas.V_CobroComprador_VentasConfirmadas V ON V.campaniaId = I.campania_venta_id
     WHERE I.estado = 1 AND I.estado_proceso IN ('REGISTRADO', 'CONFIRMADO')
       AND (I.operativo_venta_id IS NULL OR V.operativoId = I.operativo_venta_id)
       AND V.moneda IS NULL
 )
 BEGIN
     THROW 51000, N'Complete los precios de las entregas antes de registrar el cobro.', 1;
 END;
 -- Incluir cobros registrados y confirmados. Las anulaciones liberan el saldo.
 IF EXISTS (
     SELECT 1
     FROM (SELECT DISTINCT campania_venta_id, moneda FROM inserted) I
     OUTER APPLY (
         SELECT ROUND(COALESCE(SUM(V.importe), 0), 2) AS total
         FROM finanzas.V_CobroComprador_VentasConfirmadas V
         WHERE V.campaniaId = I.campania_venta_id AND V.moneda = I.moneda
     ) V
     OUTER APPLY (
         SELECT COALESCE(SUM(C.importe), 0) AS total
         FROM finanzas.CobroComprador C WITH (READCOMMITTEDLOCK)
         WHERE C.campania_venta_id = I.campania_venta_id AND C.moneda = I.moneda
           AND C.estado = 1 AND C.estado_proceso IN ('REGISTRADO', 'CONFIRMADO')
     ) C
     WHERE C.total > V.total
 )
 BEGIN
     THROW 51100, N'DESCO_COBRO_EXCESO', 1;
 END;
 -- Mantener el límite específico de los cobros asociados a un operativo.
 IF EXISTS (
     SELECT 1
     FROM (SELECT DISTINCT campania_venta_id, operativo_venta_id, moneda
           FROM inserted WHERE operativo_venta_id IS NOT NULL) I
     OUTER APPLY (
         SELECT ROUND(COALESCE(SUM(V.importe), 0), 2) AS total
         FROM finanzas.V_CobroComprador_VentasConfirmadas V
         WHERE V.campaniaId = I.campania_venta_id AND V.operativoId = I.operativo_venta_id
           AND V.moneda = I.moneda
     ) V
     OUTER APPLY (
         SELECT COALESCE(SUM(C.importe), 0) AS total
         FROM finanzas.CobroComprador C WITH (READCOMMITTEDLOCK)
         WHERE C.campania_venta_id = I.campania_venta_id
           AND C.operativo_venta_id = I.operativo_venta_id AND C.moneda = I.moneda
           AND C.estado = 1 AND C.estado_proceso IN ('REGISTRADO', 'CONFIRMADO')
     ) C
     WHERE C.total > V.total
 )
 BEGIN
     THROW 51100, N'DESCO_COBRO_EXCESO', 1;
 END;
END;
GO
