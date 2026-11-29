-- Definición vigente de finanzas.TR_E5_Liquidacion_InmutablePagada (origen V875__ATR_finanzas.TR_E5_Liquidacion_InmutablePagada.sql).
IF OBJECT_ID(N'[finanzas].[TR_E5_Liquidacion_InmutablePagada]') IS NOT NULL
BEGIN
    DROP TRIGGER [finanzas].[TR_E5_Liquidacion_InmutablePagada];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del Trigger       : finanzas.TR_E5_Liquidacion_InmutablePagada
' Descripción            : Protege la integridad de e5 liquidacion inmutable pagada ante cambios no permitidos.
' Aplicativo / Módulo    : DESCO / finanzas
*******************************************************************************************************/
CREATE   TRIGGER finanzas.TR_E5_Liquidacion_InmutablePagada
ON finanzas.LiquidacionSocio AFTER UPDATE,DELETE
AS
BEGIN
    SET NOCOUNT ON;
    -- El primer pago confirmado debe actualizar exclusivamente el estado de la liquidación.
    -- Una vez PAGADA, no se permite modificar ni eliminar ningún dato.
    IF EXISTS (
        SELECT 1
        FROM deleted D
        JOIN finanzas.LiquidacionSnapshotE5 S ON S.liquidacion_socio_id=D.liquidacion_socio_id
        LEFT JOIN inserted I ON I.liquidacion_socio_id=D.liquidacion_socio_id
        CROSS APPLY (
            SELECT COUNT_BIG(1) cantidad, COALESCE(SUM(P.importe),0) importe
            FROM finanzas.PagoSocio P WITH (UPDLOCK,HOLDLOCK)
            WHERE P.liquidacion_socio_id=D.liquidacion_socio_id
              AND P.estado=1 AND P.estado_proceso='CONFIRMADO'
        ) Q
        WHERE Q.cantidad>0
          AND (I.liquidacion_socio_id IS NULL
            OR D.estado_proceso<>'APROBADA' OR I.estado_proceso<>'PAGADA'
            OR D.estado<>1 OR I.estado<>1
            OR Q.cantidad<>1 OR Q.importe<>D.importe_neto OR D.importe_neto<=0
            OR EXISTS (
                SELECT I.participacion_campania_socio_id,I.version,I.fecha_calculo,I.importe_bruto,
                       I.total_ajustes,I.total_gastos,I.total_bonificaciones,I.importe_neto,I.moneda,I.estado
                EXCEPT
                SELECT D.participacion_campania_socio_id,D.version,D.fecha_calculo,D.importe_bruto,
                       D.total_ajustes,D.total_gastos,D.total_bonificaciones,D.importe_neto,D.moneda,D.estado
            ))
    )
        THROW 51843,N'La liquidación pagada es de consulta y no permite modificaciones.',1;
END;
GO
