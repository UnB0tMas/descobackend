-- Ejecutar después del primer inicio del backend, sobre una BD nueva de pruebas.
SET NOCOUNT ON;
IF (SELECT COUNT(1) FROM seg.Usuario)<>4 THROW 51000,N'Se esperaban cuatro cuentas iniciales.',1;
IF EXISTS (SELECT 1 FROM seg.Usuario WHERE omitir_segundo_factor_pruebas=1 OR password_hash NOT LIKE '$argon2id$%')
    THROW 51000,N'Credenciales iniciales incorrectas.',1;
IF (SELECT COUNT(DISTINCT password_hash) FROM seg.Usuario)<>4 THROW 51000,N'Se esperaban hashes independientes.',1;
IF NOT EXISTS (SELECT 1 FROM config.CargaInicial WHERE codigo='DESCO_PROD_BASE_CUENTAS_V1')
    THROW 51000,N'No se completó la carga inicial.',1;
DECLARE @uot BIGINT=(SELECT uot_id FROM org.UOT WHERE codigo='UOT_LEGACY_4');
DECLARE @ventas BIGINT=(SELECT usuario_id FROM seg.Usuario WHERE nombre_usuario='supervisor_ventas');
DECLARE @tecnica BIGINT=(SELECT usuario_id FROM seg.Usuario WHERE nombre_usuario='supervisor_tecnica');
DECLARE @almacen BIGINT=(SELECT usuario_id FROM seg.Usuario WHERE nombre_usuario='supervisor_almacen');
IF ISNULL(seg.FN_Usuario_TienePermisoUOT(@ventas,@uot,'CAJAS_ABRIR'),0)<>1
 OR ISNULL(seg.FN_Usuario_TienePermisoUOT(@ventas,@uot,'POS_OPERAR'),0)<>1
 OR ISNULL(seg.FN_Usuario_TienePermisoUOT(@ventas,@uot,'HORARIO_COMERCIAL_CONFIGURAR'),0)<>1
 OR ISNULL(seg.FN_Usuario_TienePermisoUOT(@ventas,@uot,'POS_SIN_CAJA'),0)<>0
 THROW 51000,N'Permisos de ventas incorrectos.',1;
IF (SELECT COUNT(1) FROM comercial.HorarioEmpleadoPOS H JOIN seg.Usuario U ON U.persona_id=H.empleado_id
 WHERE U.usuario_id=@ventas AND H.uot_id=@uot)<>7 THROW 51000,N'Horario inicial incompleto.',1;
IF ISNULL(seg.FN_Usuario_TienePermisoUOT(@tecnica,@uot,'SALIDAS_CONFIRMAR'),0)<>1
 OR ISNULL(seg.FN_Usuario_TienePermisoUOT(@tecnica,@uot,'APAPPSS_ACCESOS_ADMINISTRAR'),0)<>1
 OR ISNULL(seg.FN_Usuario_TienePermisoUOT(@tecnica,@uot,'UOT_ADMINISTRAR_ACCESOS'),0)<>0
 THROW 51000,N'Permisos técnicos incorrectos.',1;
IF NOT EXISTS(SELECT 1 FROM campo.SalidaResponsableUOT WHERE usuario_id=@tecnica AND uot_id=@uot AND funcion='APROBADOR' AND estado=1)
 THROW 51000,N'Falta aprobador técnico.',1;
IF ISNULL(seg.FN_Usuario_TienePermisoUOT(@almacen,@uot,'RECURSOS_CREAR'),0)<>1
 OR ISNULL(seg.FN_Usuario_TienePermisoUOT(@almacen,@uot,'SALIDAS_CONFIRMAR'),0)<>0
 THROW 51000,N'Permisos de almacén incorrectos.',1;
IF EXISTS(SELECT 1 FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1)
 OR EXISTS(SELECT 1 FROM sys.check_constraints WHERE is_disabled=1 OR is_not_trusted=1)
 THROW 51000,N'Hay restricciones deshabilitadas o sin confianza.',1;
SELECT U.nombre_usuario,R.codigo rol,UU.uot_id,UU.es_predeterminada
FROM seg.Usuario U JOIN seg.UsuarioRol UR ON UR.usuario_id=U.usuario_id AND UR.estado=1
JOIN seg.Rol R ON R.rol_id=UR.rol_id JOIN seg.UsuarioUOT UU ON UU.usuario_id=U.usuario_id AND UU.estado=1
ORDER BY U.nombre_usuario,UU.uot_id;
