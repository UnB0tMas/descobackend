-- Motivo de salida manual. No modifica los movimientos históricos ni automáticos.
IF COL_LENGTH(N'logistica.SuministroMovimiento', N'motivo_salida') IS NULL
BEGIN
    ALTER TABLE logistica.SuministroMovimiento ADD motivo_salida VARCHAR(30) NULL;
END;
GO
IF OBJECT_ID(N'logistica.CK_SuministroMovimiento_MotivoSalida', N'C') IS NULL
BEGIN
    ALTER TABLE logistica.SuministroMovimiento WITH CHECK
        ADD CONSTRAINT CK_SuministroMovimiento_MotivoSalida CHECK (
            motivo_salida IS NULL OR (tipo_movimiento = 'AJUSTE_SALIDA'
                AND motivo_salida IN ('CONSUMO_INTERNO','ROBO','PERDIDA','AVERIA','VENCIMIENTO','DETERIORO','OTRO'))
        );
END;
GO
