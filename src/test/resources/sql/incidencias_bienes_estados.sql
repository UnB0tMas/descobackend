-- DEV: ejecutar después de V826 y V827. Las pruebas revierten sus cambios.
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF @@TRANCOUNT <> 0
    THROW 51000, N'La prueba requiere una sesión sin transacciones abiertas.', 1;

DECLARE @bien BIGINT, @usuario BIGINT, @fecha DATETIME2(0) = SYSUTCDATETIME(),
        @incidente BIGINT, @resultado BIT, @mensaje NVARCHAR(300),
        @historial BIGINT, @tipo VARCHAR(30), @esperado VARCHAR(20), @i INT = 1;

SELECT TOP (1) @bien = B.bien_inventario_id, @usuario = U.usuario_id
FROM logistica.BienInventario B
JOIN seg.UsuarioUOT UU ON UU.uot_id = B.uot_id AND UU.estado = 1 AND UU.fecha_hasta IS NULL
JOIN seg.Usuario U ON U.usuario_id = UU.usuario_id AND U.estado = 1
JOIN logistica.TipoBien T ON T.tipo_bien_id = B.tipo_bien_id
WHERE B.estado = 1 AND B.estado_bien = 'DISPONIBLE'
  AND seg.FN_Usuario_TienePermisoUOT(U.usuario_id, B.uot_id, 'INVENTARIO_EDITAR') = 1
  AND (T.nombre COLLATE Modern_Spanish_CI_AI <> N'VEHICULO'
       OR EXISTS (SELECT 1 FROM logistica.Vehiculo V
                  WHERE V.vehiculo_id = B.bien_inventario_id AND V.estado = 1
                    AND NULLIF(LTRIM(RTRIM(V.placa)), '') IS NOT NULL))
  AND NOT EXISTS (SELECT 1 FROM logistica.BienIncidente I
                  WHERE I.bien_inventario_id = B.bien_inventario_id AND I.estado = 1
                    AND I.estado_incidente IN ('ABIERTO', 'EN_ATENCION'))
ORDER BY B.bien_inventario_id, U.usuario_id;

IF @bien IS NULL
    THROW 51000, N'No hay un bien disponible sin incidencias y un usuario autorizado para la prueba.', 1;

DECLARE @casos TABLE (id INT PRIMARY KEY, tipo VARCHAR(30), estado_esperado VARCHAR(20));
INSERT @casos (id, tipo, estado_esperado) VALUES
    (1, 'AVERIA', 'AVERIADO'), (2, 'ACCIDENTE', 'AVERIADO'),
    (3, 'PERDIDA', 'INACTIVO'), (4, 'ROBO', 'INACTIVO'),
    (5, 'MANTENIMIENTO', 'MANTENIMIENTO'), (6, 'OTRO', 'DISPONIBLE');

WHILE @i <= 6
BEGIN
    SELECT @tipo = tipo, @esperado = estado_esperado FROM @casos WHERE id = @i;
    BEGIN TRY
        BEGIN TRANSACTION;
        SELECT @historial = COUNT_BIG(1) FROM logistica.BienEstadoHistorial
        WHERE bien_inventario_id = @bien;

        EXEC logistica.PA_BienInventario_Ins_Incidente
            @nUsuarioId = @usuario, @nBienInventarioId = @bien, @cTipo = @tipo,
            @dFechaHora = @fecha, @cDescripcion = N'Prueba DEV de incidencia',
            @nBienIncidenteId = @incidente OUTPUT, @bResultado = @resultado OUTPUT,
            @cMensaje = @mensaje OUTPUT;

        IF ISNULL(@resultado, 0) <> 1 OR @incidente IS NULL
            THROW 51000, N'No se pudo registrar la incidencia de prueba.', 1;
        IF NOT EXISTS (SELECT 1 FROM logistica.BienInventario
                       WHERE bien_inventario_id = @bien AND estado = 1 AND estado_bien = @esperado)
            THROW 51000, N'El estado operativo no coincide con el esperado.', 1;
        IF @tipo = 'OTRO'
        BEGIN
            IF (SELECT COUNT_BIG(1) FROM logistica.BienEstadoHistorial WHERE bien_inventario_id = @bien) <> @historial
                THROW 51000, N'Otro no debe generar un cambio de estado.', 1;
            EXEC logistica.PA_BienInventario_Ins_CambioEstado
                @usuario, @bien, 'ASIGNADO', N'Prueba de asignación', @resultado OUTPUT, @mensaje OUTPUT;
            IF ISNULL(@resultado, 0) <> 1
                THROW 51000, N'Otro no debe bloquear la asignación.', 1;
        END;
        IF @tipo IN ('PERDIDA', 'ROBO')
        BEGIN
            EXEC logistica.PA_BienInventario_Ins_CambioEstado
                @usuario, @bien, 'ASIGNADO', N'Prueba de bloqueo', @resultado OUTPUT, @mensaje OUTPUT;
            IF ISNULL(@resultado, 0) <> 0
                THROW 51000, N'No debe asignarse un bien con robo o pérdida pendiente.', 1;
            EXEC logistica.PA_BienInventario_Ins_Incidente
                @nUsuarioId = @usuario, @nBienInventarioId = @bien, @cTipo = 'MANTENIMIENTO',
                @dFechaHora = @fecha, @cDescripcion = N'Prueba de prioridad',
                @nBienIncidenteId = @incidente OUTPUT, @bResultado = @resultado OUTPUT,
                @cMensaje = @mensaje OUTPUT;
            IF ISNULL(@resultado, 0) <> 1 OR NOT EXISTS
               (SELECT 1 FROM logistica.BienInventario WHERE bien_inventario_id = @bien AND estado_bien = 'INACTIVO')
                THROW 51000, N'Una incidencia posterior no debe levantar la inactividad.', 1;
            EXEC logistica.PA_BienInventario_Ins_CambioEstado
                @usuario, @bien, 'DISPONIBLE', N'Prueba de recuperación autorizada', @resultado OUTPUT, @mensaje OUTPUT;
            IF ISNULL(@resultado, 0) <> 1 OR NOT EXISTS
               (SELECT 1 FROM logistica.BienInventario WHERE bien_inventario_id = @bien AND estado_bien = 'DISPONIBLE')
                THROW 51000, N'No se pudo recuperar el bien mediante cambio autorizado.', 1;
        END;
        ROLLBACK TRANSACTION;
        PRINT CONCAT(N'Correcto: ', @tipo, N' → ', @esperado);
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
    SET @i += 1;
END;
