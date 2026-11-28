-- Ejecutar en DEV después de V887. Diagnóstico de la campaña sin insertar cobros ficticios.
DECLARE @campania BIGINT = 2;
DECLARE @venta DECIMAL(19,4), @registrado DECIMAL(19,4), @confirmado DECIMAL(19,4);
SELECT @venta = ROUND(COALESCE(SUM(V.importe), 0), 2)
FROM finanzas.V_CobroComprador_VentasConfirmadas V
WHERE V.campaniaId = @campania AND V.moneda = 'PEN';
SELECT @registrado = COALESCE(SUM(CASE WHEN C.estado_proceso = 'REGISTRADO' THEN C.importe ELSE 0 END), 0),
       @confirmado = COALESCE(SUM(CASE WHEN C.estado_proceso = 'CONFIRMADO' THEN C.importe ELSE 0 END), 0)
FROM finanzas.CobroComprador C
WHERE C.campania_venta_id = @campania AND C.moneda = 'PEN' AND C.estado = 1;
SELECT @campania AS campania, @venta AS ventaConfirmada, @registrado AS porConfirmar,
       @confirmado AS cobrado, @venta - @confirmado - @registrado AS saldoRegistrable;
SELECT V.origen, SUM(V.importe) AS ventaSinRedondear, COUNT_BIG(1) AS partidas
FROM finanzas.V_E5_VentasConfirmadas V WHERE V.campaniaId = @campania GROUP BY V.origen;
DECLARE @valorPA DECIMAL(19,4), @cobradoPA DECIMAL(19,4), @saldoPA DECIMAL(19,4), @ok BIT;
EXEC finanzas.PA_Campania_Sel_SaldoCompradorInterno @nCampaniaVentaId=@campania,
     @nTotalValorizado=@valorPA OUTPUT, @nTotalCobrado=@cobradoPA OUTPUT,
     @nSaldoPendiente=@saldoPA OUTPUT, @cMoneda='PEN', @bResultado=@ok OUTPUT;
IF ISNULL(@ok,0)<>1 OR @valorPA<>@venta OR @cobradoPA<>@confirmado OR @saldoPA<>@venta-@confirmado
BEGIN
    THROW 51000, N'QA: los saldos no coinciden.', 1;
END;
SELECT N'Consulta de saldo coherente' AS resultado;
-- Probar en UI DEV: abono parcial; segundo abono hasta el saldo exacto; confirmar ambos;
-- rechazar un céntimo adicional; anular un cobro no confirmado; añadir nuevas ventas.
