package com.franco.desco.infrastructure.bootstrap;

import com.franco.desco.infrastructure.config.SmtpMode;
import com.franco.desco.infrastructure.config.InitialBootstrapPassword;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.core.annotation.Order;
import org.springframework.core.env.Environment;
import org.springframework.core.io.ClassPathResource;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.nio.charset.StandardCharsets;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/** Instala las cuentas iniciales y permite un restablecimiento explícito, único y auditado. */
@Component
@Order(5)
public class InitialAccountsBootstrap implements ApplicationRunner {
    private static final Logger LOG = LoggerFactory.getLogger(InitialAccountsBootstrap.class);
    private static final String KEY = "DESCO_PROD_BASE_CUENTAS_V1";
    private static final String RESET_PREFIX = "DESCO_RESET_CUENTAS_";
    private static final String UOT_SARA = "UOT_LEGACY_4";
    private static final String ADMIN = "ADMINISTRADOR";
    private static final String SALES = "SUPERVISOR_VENTAS";
    private static final String TECH = "SUPERVISOR_GESTION_TECNICA";
    private static final String STORE = "SUPERVISOR_ALMACEN";
    private static final List<Account> ACCOUNTS = List.of(
            new Account("admin", "DESCO-ADMIN", "Administrador", "DESCO", ADMIN, "SS-DIRECCION", "ADMIN"),
            new Account("supervisor_ventas", "DESCO-SUP-VENTAS", "Supervisor", "Ventas", SALES, "SS-ACOPIO", "VENTAS"),
            new Account("supervisor_tecnica", "DESCO-SUP-TECNICA", "Supervisor", "Técnica", TECH, "SS-AGRONOMIA", "TECNICA"),
            new Account("supervisor_almacen", "DESCO-SUP-ALMACEN", "Supervisor", "Almacén", STORE, "SS-LOGISTICA", "ALMACEN")
    );

    private record Account(String login, String document, String names, String surname,
                           String role, String area, String emailKey) { }

    private final JdbcTemplate jdbc;
    private final PasswordEncoder encoder;
    private final Environment environment;
    private final AdministratorAccessBootstrap administratorAccess;

    public InitialAccountsBootstrap(JdbcTemplate jdbc, PasswordEncoder encoder,
                                    Environment environment, AdministratorAccessBootstrap administratorAccess) {
        this.jdbc = jdbc;
        this.encoder = encoder;
        this.environment = environment;
        this.administratorAccess = administratorAccess;
    }

    @Override
    @Transactional(rollbackFor = Exception.class)
    public void run(ApplicationArguments args) throws Exception {
        // El bloqueo transaccional serializa dos instancias que arranquen simultáneamente.
        Integer count = jdbc.queryForObject("SELECT @@TRANCOUNT", Integer.class);
        if (count == null) throw new IllegalStateException("No se pudo verificar la transacción de inicialización.");
        if (count == 0) jdbc.execute("BEGIN TRANSACTION");
        Integer lock = jdbc.queryForObject("""
                DECLARE @descoNoCount BIT = CASE WHEN (@@OPTIONS & 512) = 512 THEN 1 ELSE 0 END;
                SET NOCOUNT ON;
                DECLARE @r INT;
                EXEC @r=sys.sp_getapplock @Resource=N'DESCO:CUENTAS:V1',
                    @LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=15000,@DbPrincipal='public';
                IF @descoNoCount = 0 SET NOCOUNT OFF;
                SELECT @r;
                """, Integer.class);
        if (lock == null || lock < 0) throw new IllegalStateException("No se pudo reservar la carga inicial.");
        Integer initialized = jdbc.queryForObject("""
                SELECT COUNT(1) FROM config.CargaInicial WITH (UPDLOCK,HOLDLOCK) WHERE codigo=?
                """, Integer.class, KEY);
        String resetKey = requestedResetKey();
        if (initialized != null && initialized == 1) {
            if (resetKey != null) resetInitialPasswords(resetKey);
            return;
        }
        Integer existing = jdbc.queryForObject("SELECT COUNT(1) FROM seg.Usuario", Integer.class);
        if (existing == null || existing != 0) {
            throw new IllegalStateException("La carga inicial exige una base sin cuentas. No se modificó ninguna credencial.");
        }

        String password = resetKey == null ? InitialBootstrapPassword.resolve(environment) : resetPassword();
        boolean prod = SmtpMode.isProductionProfile(environment);
        if (prod && !environment.getProperty("app.smtp.enabled", Boolean.class, false)) {
            LOG.warn("[BOOTSTRAP] Correo deshabilitado. No se enviarán códigos; el modo de inicio de sesión depende de la política PROD sin correo.");
        }
        Set<String> emails = new HashSet<>();
        for (Account account : ACCOUNTS) {
            if (!emails.add(email(account, prod))) throw new IllegalStateException("Los correos iniciales deben ser distintos.");
        }
        long uot = one("SELECT uot_id FROM org.UOT WHERE codigo=? AND estado=1 AND es_raiz=0", UOT_SARA);
        long company = one("SELECT empresa_legacy_id FROM org.UOT WHERE uot_id=?", uot);
        long admin = 0;
        for (Account account : ACCOUNTS) {
            String hash = credentialHash(password);
            long user = createAccount(account, hash, email(account, prod), uot, company,
                    resetKey == null ? prod : resetRequiresChange(account));
            if (ADMIN.equals(account.role())) admin = user;
            if (SALES.equals(account.role())) configureSales(user, uot, admin);
            if (TECH.equals(account.role())) {
                grantTechnicalModule(user, uot, admin);
                configureResponsible(user, uot, admin, "APROBADOR");
            }
            if (STORE.equals(account.role())) configureResponsible(user, uot, admin, "ENTREGA");
        }
        // La seguridad general y los módulos activos se conservan según la política vigente.
        administratorAccess.synchronize();
        // Único catálogo que exige un usuario creador no nulo por su FK de auditoría.
        String breeds = new ClassPathResource("db/bootstrap/catalogo-razas-inicial.sql")
                .getContentAsString(StandardCharsets.UTF_8);
        for (String batch : breeds.split("(?im)^\\s*GO[ \\t]*$")) {
            if (!batch.isBlank()) jdbc.execute(batch);
        }
        requireOne("INSERT config.CargaInicial(codigo) VALUES (?);", "No se pudo registrar la carga inicial.", KEY);
        if (resetKey != null) {
            // En una BD nueva la clave solicitada ya se utilizó al crear las cuentas.
            requireOne("INSERT config.CargaInicial(codigo) VALUES (?);", "No se pudo registrar el restablecimiento.", resetKey);
            LOG.info("[BOOTSTRAP] Clave de recuperación aplicada en instalación nueva: {}.", resetKey);
        }
        LOG.info("[BOOTSTRAP] Inicialización de cuentas y accesos completada: {} cuentas.", ACCOUNTS.size());
    }

    /** El identificador se consume por BD, no por proceso ni por perfil. */
    private String requestedResetKey() {
        if (!environment.getProperty("app.bootstrap.reset-passwords", Boolean.class, false)) return null;
        String id = environment.getProperty("app.bootstrap.reset-id", "").trim();
        if (!id.matches("[A-Za-z0-9_-]{1,48}")) {
            throw new IllegalStateException("Configure app.bootstrap.reset-id (1 a 48 caracteres alfanuméricos, guion o subrayado).");
        }
        return RESET_PREFIX + id.toUpperCase(Locale.ROOT);
    }

    private String resetPassword() {
        String value = environment.getProperty("app.bootstrap.reset-password", "");
        if (value.length() < 12 || value.length() > 128 || value.isBlank()
                || !value.equals(value.strip()) || value.chars().anyMatch(Character::isISOControl)
                || !value.chars().anyMatch(Character::isUpperCase)
                || !value.chars().anyMatch(Character::isLowerCase)
                || !value.chars().anyMatch(Character::isDigit)
                || !value.chars().anyMatch(c -> !Character.isLetterOrDigit(c) && !Character.isWhitespace(c))) {
            throw new IllegalStateException("Configure app.bootstrap.reset-password: 12 a 128 caracteres, mayúscula, minúscula, número y símbolo.");
        }
        return value;
    }

    private String credentialHash(String password) {
        String hash = encoder.encode(password);
        if (!encoder.matches(password, hash)) throw new IllegalStateException("No se pudo generar la credencial.");
        return hash;
    }

    private boolean resetRequiresChange(Account account) {
        return !ADMIN.equals(account.role())
                || environment.getProperty("app.bootstrap.reset-admin-requires-change", Boolean.class, true);
    }

    private void resetInitialPasswords(String resetKey) {
        Integer applied = jdbc.queryForObject("""
                SELECT COUNT(1) FROM config.CargaInicial WITH (UPDLOCK,HOLDLOCK) WHERE codigo=?
                """, Integer.class, resetKey);
        if (applied != null && applied == 1) {
            LOG.info("[BOOTSTRAP] Restablecimiento {} ya aplicado en esta BD; no se cambian credenciales.", resetKey);
            return;
        }
        String password = resetPassword();
        // Resolver primero todas las identidades originales; nunca tocar una cuenta homónima,
        // retirada, deshabilitada o pendiente de validación.
        List<Long> users = new java.util.ArrayList<>(ACCOUNTS.size());
        for (Account account : ACCOUNTS) {
            users.add(one("""
                    SELECT U.usuario_id
                    FROM seg.Usuario U WITH (UPDLOCK,HOLDLOCK)
                    JOIN org.Persona P ON P.persona_id=U.persona_id
                    WHERE U.nombre_usuario=? AND P.tipo_documento='OTRO' AND P.numero_documento=?
                      AND U.estado=1 AND U.estado_cuenta IN ('ACTIVA','BLOQUEADA')
                    """, account.login(), account.document()));
        }
        for (int i = 0; i < users.size(); i++) {
            long user = users.get(i);
            String hash = credentialHash(password);
            boolean requiresChange = resetRequiresChange(ACCOUNTS.get(i));
            // Conservar el historial como en el flujo ordinario de restablecimiento.
            jdbc.update("""
                    INSERT seg.HistorialPassword(usuario_id,password_hash,fecha_desde,fecha_hasta,motivo,estado)
                    SELECT U.usuario_id,U.password_hash,COALESCE(U.fecha_cambio_password,U.fecha_creacion),
                           SYSUTCDATETIME(),N'Versión anterior al restablecimiento de instalación.',0
                    FROM seg.Usuario U WHERE U.usuario_id=?
                      AND NOT EXISTS (SELECT 1 FROM seg.HistorialPassword H WITH (UPDLOCK,HOLDLOCK)
                                      WHERE H.usuario_id=U.usuario_id AND H.estado=1 AND H.fecha_hasta IS NULL)
                    """, user);
            jdbc.update("""
                    UPDATE seg.HistorialPassword SET fecha_hasta=SYSUTCDATETIME(),estado=0
                    WHERE usuario_id=? AND estado=1 AND fecha_hasta IS NULL
                    """, user);
            requireOne("""
                    INSERT seg.HistorialPassword(usuario_id,password_hash,fecha_desde,motivo,estado)
                    VALUES (?,?,SYSUTCDATETIME(),N'Restablecimiento de instalación.',1);
                    """, "No se pudo registrar el historial de contraseña.", user, hash);
            requireOne("""
                    UPDATE seg.Usuario SET password_hash=?,fecha_cambio_password=SYSUTCDATETIME(),
                        requiere_cambio_password=?,intentos_fallidos=0,fecha_ultimo_intento_fallido=NULL,
                        bloqueado_hasta=NULL,estado_cuenta='ACTIVA'
                    WHERE usuario_id=? AND estado=1 AND estado_cuenta IN ('ACTIVA','BLOQUEADA');
                    """, "No se pudo actualizar la cuenta inicial.", hash, requiresChange, user);
            // No cambiar roles, MFA, correos ni permisos. Invalidar códigos anteriores.
            jdbc.update("""
                    UPDATE seg.CodigoUnSoloUso SET fecha_invalidacion=SYSUTCDATETIME(),estado=0
                    WHERE usuario_id=? AND estado=1 AND fecha_uso IS NULL AND fecha_invalidacion IS NULL
                    """, user);
            Integer revoked = jdbc.queryForObject("""
                    DECLARE @descoNoCount BIT = CASE WHEN (@@OPTIONS & 512) = 512 THEN 1 ELSE 0 END;
                    SET NOCOUNT ON;
                    DECLARE @cantidad INT, @ok BIT;
                    EXEC seg.PA_Seguridad_Upd_RevocarSesionesUsuario
                         @nUsuarioId=?, @cMotivo=N'Restablecimiento de instalación.',
                         @nSesionExcluirId=NULL, @bIncrementarTokenVersion=1,
                         @nCantidadSesionesRevocadas=@cantidad OUTPUT, @bResultado=@ok OUTPUT;
                    IF @descoNoCount = 0 SET NOCOUNT OFF;
                    SELECT CONVERT(INT,ISNULL(@ok,0));
                    """, Integer.class, user);
            if (!Integer.valueOf(1).equals(revoked)) throw new IllegalStateException("No se pudieron revocar las sesiones previas.");
            Integer audited = jdbc.queryForObject("""
                    DECLARE @descoNoCount BIT = CASE WHEN (@@OPTIONS & 512) = 512 THEN 1 ELSE 0 END;
                    SET NOCOUNT ON;
                    DECLARE @id BIGINT, @ok BIT, @motivo NVARCHAR(500)=?;
                    EXEC auditoria.PA_Auditoria_Ins_Evento
                         @nUsuarioId=NULL, @cAccion='RESTABLECER_PASSWORD', @cEsquemaEntidad=N'seg',
                         @cNombreEntidad=N'Usuario', @cIdentificador=?, @cMotivo=@motivo,
                         @cResultado='EXITOSO', @nAuditoriaEventoId=@id OUTPUT, @bResultado=@ok OUTPUT;
                    IF @descoNoCount = 0 SET NOCOUNT OFF;
                    SELECT CONVERT(INT,ISNULL(@ok,0));
                    """, Integer.class, "Restablecimiento de instalación: " + resetKey, Long.toString(user));
            if (!Integer.valueOf(1).equals(audited)) throw new IllegalStateException("No se pudo registrar la auditoría de recuperación.");
        }
        requireOne("INSERT config.CargaInicial(codigo) VALUES (?);", "No se pudo registrar el restablecimiento.", resetKey);
        LOG.info("[BOOTSTRAP] Restablecimiento {} aplicado a {} cuentas.", resetKey, users.size());
    }

    // @@ROWCOUNT es independiente del conteo de actualización enviado por JDBC.
    private void requireOne(String sql, String message, Object... params) {
        Integer affected = jdbc.queryForObject("""
                DECLARE @descoNoCount BIT = CASE WHEN (@@OPTIONS & 512) = 512 THEN 1 ELSE 0 END;
                SET NOCOUNT ON;
                """ + sql + """

                DECLARE @descoAffected INT = @@ROWCOUNT;
                IF @descoNoCount = 0 SET NOCOUNT OFF;
                SELECT @descoAffected;
                """, Integer.class, params);
        if (!Integer.valueOf(1).equals(affected)) {
            throw new IllegalStateException(message + " Filas afectadas: " + affected);
        }
    }

    private String email(Account account, boolean prod) {
        String value = environment.getProperty("DESCO_BOOTSTRAP_EMAIL_" + account.emailKey(), "").trim().toLowerCase(Locale.ROOT);
        if (value.isEmpty() && !prod) return account.login() + "@desco.invalid";
        if (!value.matches("[^@\\s]+@[^@\\s]+\\.[^@\\s]+") || value.endsWith(".invalid") || value.length() > 180) {
            throw new IllegalStateException("Configure un correo válido para " + account.emailKey() + ".");
        }
        return value;
    }

    private long one(String sql, Object... params) {
        List<Long> values = jdbc.query(sql, (rs, index) -> rs.getLong(1), params);
        if (values.size() != 1 || values.getFirst() <= 0) throw new IllegalStateException("Referencia inicial inexistente o ambigua.");
        return values.getFirst();
    }

    private long createAccount(Account a, String hash, String email, long uot, long company, boolean requiresChange) {
        long role = one("SELECT rol_id FROM seg.Rol WHERE codigo=? AND estado=1", a.role());
        long area = one("SELECT area_id FROM org.Area WHERE codigo=? AND uot_id=? AND estado=1", a.area(), uot);
        jdbc.update("""
                INSERT org.Persona(tipo_documento,numero_documento,nombres,apellido_paterno,correo,estado)
                VALUES ('OTRO',?,?,?,?,1)
                """, a.document(), a.names(), a.surname(), email);
        long person = one("SELECT persona_id FROM org.Persona WHERE tipo_documento='OTRO' AND numero_documento=?", a.document());
        jdbc.update("""
                INSERT org.Empleado(empleado_id,empresa_id,codigo_empleado,fecha_ingreso,estado)
                VALUES (?,?,?,CONVERT(date,SYSUTCDATETIME()),1)
                """, person, company, a.document());
        // El trigger de org.Empleado ya crea el vínculo UOT; completar sus datos sin duplicarlo.
        jdbc.update("""
                INSERT org.EmpleadoUOT(empleado_id,uot_id,es_principal,fecha_desde,estado,codigo_empleado,fecha_ingreso)
                SELECT ?,?,1,CONVERT(date,SYSUTCDATETIME()),1,?,CONVERT(date,SYSUTCDATETIME())
                WHERE NOT EXISTS (
                    SELECT 1 FROM org.EmpleadoUOT WITH (UPDLOCK,HOLDLOCK)
                    WHERE empleado_id=? AND uot_id=? AND estado=1 AND fecha_hasta IS NULL)
                """, person, uot, a.document(), person, uot);
        jdbc.update("""
                UPDATE org.EmpleadoUOT
                SET codigo_empleado=?, fecha_ingreso=CONVERT(date,SYSUTCDATETIME())
                WHERE empleado_id=? AND uot_id=? AND estado=1 AND fecha_hasta IS NULL
                """, a.document(), person, uot);
        jdbc.update("""
                INSERT org.EmpleadoArea(empleado_id,area_id,cargo,fecha_desde,estado)
                VALUES (?,?,?,CONVERT(date,SYSUTCDATETIME()),1)
                """, person, area, a.names() + " " + a.surname());
        jdbc.update("""
                INSERT seg.Usuario(persona_id,nombre_usuario,password_hash,estado,estado_cuenta,
                    requiere_cambio_password,segundo_factor_habilitado,omitir_segundo_factor_pruebas,fecha_cambio_password)
                VALUES (?,?,?,1,'ACTIVA',?, ?,0,SYSUTCDATETIME())
                """, person, a.login(), hash, requiresChange, ADMIN.equals(a.role()));
        long user = one("SELECT usuario_id FROM seg.Usuario WHERE nombre_usuario=? AND persona_id=?", a.login(), person);
        // Los triggers vigentes sincronizan UsuarioUOT y UsuarioUOTRol. El respaldo es idempotente.
        jdbc.update("""
                INSERT seg.UsuarioUOT(usuario_id,uot_id,es_predeterminada,fecha_desde,estado)
                SELECT ?,?,1,SYSUTCDATETIME(),1 WHERE NOT EXISTS (
                    SELECT 1 FROM seg.UsuarioUOT WHERE usuario_id=? AND uot_id=? AND estado=1 AND fecha_hasta IS NULL)
                """, user, uot, user, uot);
        jdbc.update("INSERT seg.UsuarioRol(usuario_id,rol_id,fecha_desde,estado) VALUES (?,?,SYSUTCDATETIME(),1)", user, role);
        long membership = one("SELECT usuario_uot_id FROM seg.UsuarioUOT WHERE usuario_id=? AND uot_id=? AND estado=1 AND fecha_hasta IS NULL", user, uot);
        jdbc.update("""
                INSERT seg.UsuarioUOTRol(usuario_uot_id,rol_id,fecha_desde,estado)
                SELECT ?,?,SYSUTCDATETIME(),1 WHERE NOT EXISTS (
                    SELECT 1 FROM seg.UsuarioUOTRol WHERE usuario_uot_id=? AND rol_id=? AND estado=1 AND fecha_hasta IS NULL)
                """, membership, role, membership, role);
        // El correo de seguridad es suministrado y autorizado por el responsable de la instalación.
        jdbc.update("""
                INSERT seg.UsuarioCorreoSeguridad(usuario_id,correo,correo_normalizado,es_principal,
                    es_verificado,fecha_verificacion,fecha_desde,estado)
                VALUES (?,?,?,1,1,SYSUTCDATETIME(),SYSUTCDATETIME(),1)
                """, user, email, email);
        return user;
    }

    private void configureSales(long user, long uot, long admin) {
        long person = one("SELECT persona_id FROM seg.Usuario WHERE usuario_id=?", user);
        jdbc.update("""
                INSERT comercial.AccesoEmpleadoPOS(uot_id,empleado_id,habilitado,motivo,usuario_actualizacion_id)
                VALUES (?,?,1,N'Acceso inicial de ventas',?)
                """, uot, person, admin);
        jdbc.update("""
                INSERT comercial.HorarioAtencionUOT(uot_id,hora_inicio,hora_fin,usuario_actualizacion_id)
                VALUES (?,'00:00:00','23:59:59',?)
                """, uot, admin);
        jdbc.update("""
                INSERT comercial.HorarioEmpleadoPOS(uot_id,empleado_id,dia_semana,hora_inicio,hora_fin,usuario_registro_id)
                SELECT ?,?,D.dia,'00:00:00','23:59:59',?
                FROM (VALUES (1),(2),(3),(4),(5),(6),(7)) D(dia)
                """, uot, person, admin);
        jdbc.update("""
                INSERT comercial.CajaPOS(uot_id,codigo,nombre,usuario_creacion_id,estado)
                VALUES (?,'SS-CAJA-01',N'Caja principal',?,1)
                """, uot, admin);
    }

    private void grantTechnicalModule(long user, long uot, long admin) {
        // No se conceden permisos especiales sin convenio vigente ni fuera de la UOT.
        jdbc.update("""
                INSERT seg.UsuarioUOTPermiso(usuario_uot_id,permiso_id,permitido,motivo,fecha_desde,estado,asignado_por_usuario_id)
                SELECT UU.usuario_uot_id,P.permiso_id,1,N'Acceso técnico inicial',SYSUTCDATETIME(),1,?
                FROM seg.UsuarioUOT UU
                JOIN seg.UsuarioUOTRol UR ON UR.usuario_uot_id=UU.usuario_uot_id AND UR.estado=1
                JOIN seg.RolPermiso RP ON RP.rol_id=UR.rol_id AND RP.estado=1
                JOIN seg.Permiso P ON P.permiso_id=RP.permiso_id AND P.estado=1
                JOIN seg.ModuloEspecialPermiso MP ON MP.permiso_id=P.permiso_id
                JOIN seg.ModuloEspecial M ON M.modulo_especial_id=MP.modulo_especial_id AND M.estado=1
                WHERE UU.usuario_id=? AND UU.uot_id=? AND UU.estado=1
                  AND M.codigo='COMERCIALIZACION_ASOCIATIVA'
                  AND EXISTS (SELECT 1 FROM org.ConvenioModuloEspecial CM
                      JOIN org.ConvenioUOTOrganizacion C ON C.convenio_uot_organizacion_id=CM.convenio_uot_organizacion_id
                      JOIN org.Empresa E ON E.empresa_id=C.empresa_id AND E.estado=1
                      WHERE CM.modulo_especial_id=M.modulo_especial_id AND CM.estado=1 AND C.uot_id=UU.uot_id AND C.estado=1
                        AND (C.fecha_inicio IS NULL OR C.fecha_inicio<=CONVERT(date,SYSUTCDATETIME()))
                        AND (C.fecha_fin IS NULL OR C.fecha_fin>=CONVERT(date,SYSUTCDATETIME())))
                  AND NOT EXISTS (SELECT 1 FROM seg.UsuarioUOTPermiso UP
                      WHERE UP.usuario_uot_id=UU.usuario_uot_id AND UP.permiso_id=P.permiso_id AND UP.estado=1)
                """, admin, user, uot);
    }

    private void configureResponsible(long user, long uot, long admin, String function) {
        jdbc.update("""
                INSERT campo.SalidaResponsableUOT(uot_id,usuario_id,funcion,prioridad,suplente,estado,actualizado_por)
                VALUES (?,?,?,1,0,1,?)
                """, uot, user, function, admin);
    }
}
