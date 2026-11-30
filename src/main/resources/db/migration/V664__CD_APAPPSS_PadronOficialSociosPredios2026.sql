-- Padron oficial APAPPSS 2026. Fuente: Padron_de_socios_2026.xlsx (50 filas).
-- Migracion de datos reales: todos los ambientes, incluida produccion.
-- Sin cuentas de usuario, cultivos, coordenadas ni fechas de afiliacion historicas inventadas.
-- Nombres provisionales de predio = UBICACION literal del Excel.
-- Cada socio es PROPIETARIO y titular PRINCIPAL de su predio, segun confirmacion del usuario.
-- Porcentaje NULL: no se proporciono un porcentaje de titularidad documentado.
-- Revisar antes de PROD: telefonos de filas 33-35 (foto poco nitida); se conserva el Excel.
-- Fila 41: VDA DE ACAPANA se conserva en apellido_materno por falta de campo para apellido de casada.
-- Geografia: Vilcar/Colta (INGEMMET A7640); Rivacayco/Parinacochas (UBIGEO INEI 050707).
SET NOCOUNT ON;
SET XACT_ABORT ON;
DECLARE @Hoy DATE = CONVERT(DATE, DATEADD(HOUR,-5,SYSUTCDATETIME()));
DECLARE @Asociacion BIGINT, @Uot BIGINT, @Convenio BIGINT, @Coincidencias INT;
DECLARE @Padron TABLE (
    orden INT PRIMARY KEY, nombre_original NVARCHAR(200) NOT NULL,
    dni VARCHAR(8) UNIQUE NOT NULL, nombres NVARCHAR(100) NOT NULL,
    apellido_paterno NVARCHAR(80) NOT NULL, apellido_materno NVARCHAR(80) NOT NULL,
    telefono VARCHAR(30) NOT NULL, ubicacion_original NVARCHAR(150) NOT NULL,
    area_original NVARCHAR(30) NOT NULL, area_ha DECIMAL(10,4) NOT NULL,
    distrito_codigo CHAR(6) NOT NULL, centro_nombre NVARCHAR(150) NOT NULL
);
INSERT @Padron (orden,nombre_original,dni,nombres,apellido_paterno,apellido_materno,telefono,
                ubicacion_original,area_original,area_ha,distrito_codigo,centro_nombre)
VALUES
    (1, N'AYQUIPA SANTI, Soledad Consuelo', N'40246875', N'Soledad Consuelo', N'AYQUIPA', N'SANTI', N'996785448', N'PAUZA', N'0.5 Has', 0.5000, N'050801', N'PAUSA'),
    (2, N'BENITES DIAZ, Cristhian Oscar', N'40576301', N'Cristhian Oscar', N'BENITES', N'DIAZ', N'913165107', N'SACRACA', N'1500 m²', 0.1500, N'050804', N'SAN SEBASTIAN DE SACCRA'),
    (3, N'CACERES FALCON, Telmo Simión', N'28997397', N'Telmo Simión', N'CACERES', N'FALCON', N'956560913', N'SACRACA', N'1.0 Has', 1.0000, N'050804', N'SAN SEBASTIAN DE SACCRA'),
    (4, N'CAJA RAMIREZ, Francisco Beltrán', N'07844514', N'Francisco Beltrán', N'CAJA', N'RAMIREZ', N'938397797', N'RIVACAYCO', N'2.0 Has', 2.0000, N'050707', N'SAN FRANCISCO DE RIVACAYCO'),
    (5, N'CANALES GUARDIA, Juan Aurelio', N'28978464', N'Juan Aurelio', N'CANALES', N'GUARDIA', N'978582532', N'PAUZA', N'0.5 Has', 0.5000, N'050801', N'PAUSA'),
    (6, N'CARHUAS QUISPE, Jorge Pavel', N'43041134', N'Jorge Pavel', N'CARHUAS', N'QUISPE', N'925650221', N'PAUZA', N'1.0 Has', 1.0000, N'050801', N'PAUSA'),
    (7, N'CASAVERDE GUTIERREZ, Jessica Cindy', N'43003068', N'Jessica Cindy', N'CASAVERDE', N'GUTIERREZ', N'913444485', N'PAUZA', N'0.5 Has', 0.5000, N'050801', N'PAUSA'),
    (8, N'CASTAÑEDA ALVAREZ, Flora', N'06834094', N'Flora', N'CASTAÑEDA', N'ALVAREZ', N'969562108', N'MIRMACA', N'1.0 Has', 1.0000, N'050801', N'SANTO DOMINGO DE MIRMACA'),
    (9, N'CASTAÑEDA ALVAREZ, Luis Celso', N'28977937', N'Luis Celso', N'CASTAÑEDA', N'ALVAREZ', N'965254171', N'MIRMACA', N'2000 m²', 0.2000, N'050801', N'SANTO DOMINGO DE MIRMACA'),
    (10, N'CORONADO YUCRA, Ismael Fermín', N'41429947', N'Ismael Fermín', N'CORONADO', N'YUCRA', N'964926866', N'SACRACA', N'1000 m²', 0.1000, N'050804', N'SAN SEBASTIAN DE SACCRA'),
    (11, N'CURI ROMERO, Wilfredo Santiago', N'28971294', N'Wilfredo Santiago', N'CURI', N'ROMERO', N'951641739', N'SACRACA', N'0.5 Has', 0.5000, N'050804', N'SAN SEBASTIAN DE SACCRA'),
    (12, N'CUTISACA SUCARI, Tomás', N'28977202', N'Tomás', N'CUTISACA', N'SUCARI', N'961480358', N'PAUZA', N'2500 m²', 0.2500, N'050801', N'PAUSA'),
    (13, N'DIAZ GARCIA, Elmer', N'45800875', N'Elmer', N'DIAZ', N'GARCIA', N'953962335', N'SACRACA', N'3800 m²', 0.3800, N'050804', N'SAN SEBASTIAN DE SACCRA'),
    (14, N'DIAZ GARCIA, Juan Modesto', N'42569980', N'Juan Modesto', N'DIAZ', N'GARCIA', N'978760673', N'SACRACA', N'3000 m²', 0.3000, N'050804', N'SAN SEBASTIAN DE SACCRA'),
    (15, N'DIAZ MEDINA, Dorila', N'09010647', N'Dorila', N'DIAZ', N'MEDINA', N'954154736', N'ACOPAMPA-PAUZA', N'8000 m²', 0.8000, N'050801', N'ACOPAMPA'),
    (16, N'DIAZ MEDINA, Justo Félix', N'08991350', N'Justo Félix', N'DIAZ', N'MEDINA', N'997704589', N'ACOPAMPA-PAUZA', N'4000 m²', 0.4000, N'050801', N'ACOPAMPA'),
    (17, N'FRANCO VILLAVERDE, Ángel Custodio', N'28977616', N'Ángel Custodio', N'FRANCO', N'VILLAVERDE', N'997486765', N'RENCO-PAUZA', N'0.5 Has', 0.5000, N'050801', N'RENCO'),
    (18, N'FRANCO VILLAVERDE, Carmen Rosa', N'28977884', N'Carmen Rosa', N'FRANCO', N'VILLAVERDE', N'959524713', N'RENCO-PAUZA', N'0.5 Has', 0.5000, N'050801', N'RENCO'),
    (19, N'FRANCO VILLAVERDE, Eugenia María Rita', N'06199314', N'Eugenia María Rita', N'FRANCO', N'VILLAVERDE', N'945307394', N'RENCO-PAUZA', N'0.5 Has', 0.5000, N'050801', N'RENCO'),
    (20, N'FRANCO VILLAVERDE, Lucia Elsa', N'28977215', N'Lucia Elsa', N'FRANCO', N'VILLAVERDE', N'985487244', N'RENCO-PAUZA', N'0.5 Has', 0.5000, N'050801', N'RENCO'),
    (21, N'FRANCO VILLAVERDE, Walter', N'06792036', N'Walter', N'FRANCO', N'VILLAVERDE', N'935019308', N'RENCO-PAUZA', N'1.0 Has', 1.0000, N'050801', N'RENCO'),
    (22, N'GARCIA SIVIRICHI, Pastora Clinia', N'28997689', N'Pastora Clinia', N'GARCIA', N'SIVIRICHI', N'997289291', N'SAN JUAN', N'0.5 Has', 0.5000, N'050804', N'SAN JUAN'),
    (23, N'GUARDIA GALLEGOS, Wilfredo Yumar', N'10483433', N'Wilfredo Yumar', N'GUARDIA', N'GALLEGOS', N'999138370', N'PAUZA', N'1.5 Has', 1.5000, N'050801', N'PAUSA'),
    (24, N'GUARDIA ROSAS, Raúl Fernando', N'06083322', N'Raúl Fernando', N'GUARDIA', N'ROSAS', N'990444132', N'MIRMACA', N'0.5 Has', 0.5000, N'050801', N'SANTO DOMINGO DE MIRMACA'),
    (25, N'GUTIERREZ ALVAREZ, Lucia Percy', N'28977401', N'Lucia Percy', N'GUTIERREZ', N'ALVAREZ', N'913252585', N'PAUZA', N'0.5 Has', 0.5000, N'050801', N'PAUSA'),
    (26, N'GUTIERREZ BENITES, Jesús', N'28971203', N'Jesús', N'GUTIERREZ', N'BENITES', N'950320847', N'SACRACA', N'1.0 Has', 1.0000, N'050804', N'SAN SEBASTIAN DE SACCRA'),
    (27, N'GUTIERREZ MEDINA, Juan Gilberto', N'08958251', N'Juan Gilberto', N'GUTIERREZ', N'MEDINA', N'959399483', N'ACOPAMPA-PAUZA', N'0.5 Has', 0.5000, N'050801', N'ACOPAMPA'),
    (28, N'HUARCAYA ANAMPA, Jimmy Junior', N'70243097', N'Jimmy Junior', N'HUARCAYA', N'ANAMPA', N'902665524', N'SAN JUAN', N'0.5 Has', 0.5000, N'050804', N'SAN JUAN'),
    (29, N'MOLINA DE LA CRUZ, Celia Bertha', N'28997388', N'Celia Bertha', N'MOLINA', N'DE LA CRUZ', N'955960006', N'PAUZA', N'0.5 Has', 0.5000, N'050801', N'PAUSA'),
    (30, N'MORAN HUARANCA, Lilia', N'10648577', N'Lilia', N'MORAN', N'HUARANCA', N'987065666', N'MARCABAMBA', N'7000 m²', 0.7000, N'050805', N'MARCABAMBA'),
    (31, N'QUIJUA CENTENO, Augusto', N'10013902', N'Augusto', N'QUIJUA', N'CENTENO', N'953493360', N'PAUZA', N'3000 m²', 0.3000, N'050801', N'PAUSA'),
    (32, N'ANAMPA ANAMPA, Máximo Quintiliano', N'28996861', N'Máximo Quintiliano', N'ANAMPA', N'ANAMPA', N'971896014', N'PAUZA', N'0.5 Has', 0.5000, N'050801', N'PAUSA'),
    (33, N'QUISPE ESPINOZA, Pedro Gregorio', N'28977845', N'Pedro Gregorio', N'QUISPE', N'ESPINOZA', N'992190003', N'MIRMACA', N'1.0 Has', 1.0000, N'050801', N'SANTO DOMINGO DE MIRMACA'),
    (34, N'QUISPE HUARANCA, Jessica Yanely', N'44341497', N'Jessica Yanely', N'QUISPE', N'HUARANCA', N'956777987', N'PAUZA', N'9000 m²', 0.9000, N'050801', N'PAUSA'),
    (35, N'QUISPE MONTES, Vicente Raúl', N'28999226', N'Vicente Raúl', N'QUISPE', N'MONTES', N'988159300', N'PAUZA', N'1.2 Has', 1.2000, N'050801', N'PAUSA'),
    (36, N'RAMOS CACSIRI, Avelino', N'30951813', N'Avelino', N'RAMOS', N'CACSIRI', N'947544753', N'PAUZA', N'0.5 Has', 0.5000, N'050801', N'PAUSA'),
    (37, N'SALCEDO HUAYTA, Josefa Dora', N'28978411', N'Josefa Dora', N'SALCEDO', N'HUAYTA', N'941963389', N'PAUZA', N'1.0 Has', 1.0000, N'050801', N'PAUSA'),
    (38, N'SULCA DIAZ, Maura Justina', N'28997673', N'Maura Justina', N'SULCA', N'DIAZ', N'977110729', N'SACRACA', N'500 m²', 0.0500, N'050804', N'SAN SEBASTIAN DE SACCRA'),
    (39, N'SUPANTA ROSAS, Mamerto', N'28977995', N'Mamerto', N'SUPANTA', N'ROSAS', N'980032035', N'PAUZA', N'1.0 Has', 1.0000, N'050801', N'PAUSA'),
    (40, N'TEVES SUPANTA, Ronal Mijael', N'45013414', N'Ronal Mijael', N'TEVES', N'SUPANTA', N'956555576', N'PAUZA', N'0.5 Has', 0.5000, N'050801', N'PAUSA'),
    (41, N'TITO VDA DE ACAPANA, Yolanda Adriana', N'28977479', N'Yolanda Adriana', N'TITO', N'VDA DE ACAPANA', N'980261834', N'PAUZA', N'0.5 Has', 0.5000, N'050801', N'PAUSA'),
    (42, N'SARASI ILAVE AQUILA', N'28972880', N'AQUILA', N'SARASI', N'ILAVE', N'982728054', N'MARCABAMBA', N'1.0 Has', 1.0000, N'050805', N'MARCABAMBA'),
    (43, N'FERNANDEZ BARRIENTOS FREDDY', N'15428861', N'FREDDY', N'FERNANDEZ', N'BARRIENTOS', N'938674808', N'MARCABAMBA', N'0.5 Has', 0.5000, N'050805', N'MARCABAMBA'),
    (44, N'JIMENEZ MEDINA ROBERTO SIXTO', N'44169155', N'ROBERTO SIXTO', N'JIMENEZ', N'MEDINA', N'953331477', N'MARCABAMBA', N'1.0 Has', 1.0000, N'050805', N'MARCABAMBA'),
    (45, N'CONDORI BARZOLA REBECA', N'41403931', N'REBECA', N'CONDORI', N'BARZOLA', N'933613795', N'MARCABAMBA', N'0.5 Has', 0.5000, N'050805', N'MARCABAMBA'),
    (46, N'DE LA CRUZ GUTIERREZ CARLOS', N'28848028', N'CARLOS', N'DE LA CRUZ', N'GUTIERREZ', N'983683447', N'PAUZA', N'2500 m²', 0.2500, N'050801', N'PAUSA'),
    (47, N'ANCCO CRUZ AMELIA', N'41541977', N'AMELIA', N'ANCCO', N'CRUZ', N'974574586', N'MARCABAMBA', N'8000 m²', 0.8000, N'050805', N'MARCABAMBA'),
    (48, N'ANAMPA PRADO VERONICA', N'60339161', N'VERONICA', N'ANAMPA', N'PRADO', N'913045501', N'SAN JUAN', N'1.5 has', 1.5000, N'050804', N'SAN JUAN'),
    (49, N'PAUCARIMA HUANCA ELIO INOCENCIO', N'28997331', N'ELIO INOCENCIO', N'PAUCARIMA', N'HUANCA', N'966141048', N'VILCAR', N'1.5 has', 1.5000, N'050802', N'VILCAR'),
    (50, N'LANOIRE ESPINOZA JOSÉ LUIS', N'28999237', N'JOSÉ LUIS', N'LANOIRE', N'ESPINOZA', N'944209476', N'PAUZA', N'0.5 Has', 0.5000, N'050801', N'PAUSA');
DECLARE @Resultado TABLE (orden INT PRIMARY KEY, persona_id BIGINT NOT NULL UNIQUE,
                          predio_id BIGINT NOT NULL UNIQUE);
BEGIN TRY
    BEGIN TRANSACTION;
    IF (SELECT COUNT(*) FROM @Padron) <> 50 OR EXISTS (
        SELECT 1 FROM @Padron WHERE LEN(dni)<>8 OR dni LIKE '%[^0-9]%'
        OR LEN(telefono)<>9 OR telefono LIKE '%[^0-9]%' OR area_ha<=0)
        THROW 51600, N'Padron APAPPSS incompleto o invalido.', 1;
    -- Resolver por RUC y codigo territorial: no depender de IDs de DEV.
    SELECT @Coincidencias=COUNT(*), @Asociacion=MIN(A.asociacion_id),
           @Uot=MIN(U.uot_id), @Convenio=MIN(C.convenio_uot_organizacion_id)
    FROM org.Empresa E WITH (UPDLOCK,HOLDLOCK)
    JOIN org.Asociacion A ON A.asociacion_id=E.empresa_id AND A.estado=1
    JOIN org.UOT U ON U.uot_id=A.uot_id AND U.estado=1
    JOIN org.ConvenioUOTOrganizacion C ON C.empresa_id=E.empresa_id
      AND C.uot_id=U.uot_id AND C.tipo_vinculo='ASOCIACION' AND C.estado=1
      AND C.fecha_inicio<=@Hoy AND (C.fecha_fin IS NULL OR C.fecha_fin>=@Hoy)
    WHERE E.ruc='20602771394' AND E.estado=1 AND U.codigo='UOT_LEGACY_4';
    IF @Coincidencias<>1 THROW 51601, N'APAPPSS: asociacion, UOT o convenio vigente no univoco.',1;
    IF NOT EXISTS (SELECT 1 FROM config.CatalogoRecursoValor
       WHERE catalogo='TIPO_TITULARIDAD_PREDIO' AND codigo='PROPIETARIO' AND estado=1)
       THROW 51602,N'Falta el tipo de titularidad PROPIETARIO.',1;
    IF OBJECT_ID(N'org.SQ_CodigoSocio',N'SO') IS NULL OR OBJECT_ID(N'prod.SQ_CodigoPredio',N'SO') IS NULL
       THROW 51603,N'Faltan las secuencias oficiales de socios o predios.',1;

    -- El catalogo base V2 solo incluye Paucar del Sara Sara y Lima.
    -- Completar exclusivamente la geografia necesaria y comprobada; no modificar filas existentes.
    IF NOT EXISTS (SELECT 1 FROM geo.Departamento WHERE departamento_codigo='05' AND estado=1)
       THROW 51604,N'Falta el departamento Ayacucho activo.',1;
    IF NOT EXISTS (SELECT 1 FROM geo.Provincia WITH (UPDLOCK,HOLDLOCK) WHERE provincia_codigo='0507')
        INSERT geo.Provincia(provincia_codigo,departamento_codigo,nombre,estado)
        VALUES('0507','05',N'PARINACOCHAS',1);
    IF NOT EXISTS (SELECT 1 FROM geo.Provincia WHERE provincia_codigo='0507' AND departamento_codigo='05' AND estado=1)
       THROW 51604,N'Provincia Parinacochas inconsistente.',1;
    IF NOT EXISTS (SELECT 1 FROM geo.Distrito WITH (UPDLOCK,HOLDLOCK) WHERE distrito_codigo='050707')
        INSERT geo.Distrito(distrito_codigo,provincia_codigo,nombre,estado)
        VALUES('050707','0507',N'SAN FRANCISCO DE RIVACAYCO',1);
    IF EXISTS (SELECT 1 FROM @Padron X LEFT JOIN geo.Distrito D
       ON D.distrito_codigo=X.distrito_codigo AND D.estado=1 WHERE D.distrito_codigo IS NULL)
       THROW 51604,N'Falta un distrito activo del padron.',1;
    IF EXISTS (SELECT 1 FROM geo.Distrito WHERE distrito_codigo='050707' AND provincia_codigo<>'0507')
       THROW 51604,N'Distrito Rivacayco inconsistente.',1;

    DECLARE @Orden INT=1,@Dni VARCHAR(8),@Nombres NVARCHAR(100),@AP NVARCHAR(80),@AM NVARCHAR(80),
        @Tel VARCHAR(30),@Lugar NVARCHAR(150),@AreaOriginal NVARCHAR(30),@Area DECIMAL(10,4),
        @Distrito CHAR(6),@CentroNombre NVARCHAR(150),@Centro BIGINT,@Persona BIGINT,@Predio BIGINT,
        @Ubi BIGINT,@UbiPersona BIGINT,@Sec BIGINT,@Codigo VARCHAR(40),@Obs NVARCHAR(500),@Error NVARCHAR(2048);
    WHILE @Orden<=50
    BEGIN
        SELECT @Dni=dni,@Nombres=nombres,@AP=apellido_paterno,@AM=apellido_materno,
            @Tel=telefono,@Lugar=ubicacion_original,@AreaOriginal=area_original,@Area=area_ha,
            @Distrito=distrito_codigo,@CentroNombre=centro_nombre FROM @Padron WHERE orden=@Orden;
        SELECT @Centro=NULL,@Persona=NULL,@Predio=NULL,@Ubi=NULL,@UbiPersona=NULL;
        SELECT @Coincidencias=COUNT(*),@Centro=MIN(centro_poblado_id)
        FROM geo.CentroPoblado WITH (UPDLOCK,HOLDLOCK)
        WHERE distrito_codigo=@Distrito AND nombre COLLATE Latin1_General_100_CI_AI=@CentroNombre COLLATE Latin1_General_100_CI_AI;
        IF @Coincidencias>1 THROW 51605,N'Centro poblado ambiguo.',1;
        IF @Centro IS NULL
        BEGIN
            INSERT geo.CentroPoblado(distrito_codigo,nombre,codigo_inei,estado)
            VALUES(@Distrito,@CentroNombre,NULL,1);
            SET @Centro=CONVERT(BIGINT,SCOPE_IDENTITY());
        END;
        IF NOT EXISTS (SELECT 1 FROM geo.CentroPoblado WHERE centro_poblado_id=@Centro AND estado=1)
            THROW 51605,N'Centro poblado inactivo; regularizar antes de importar.',1;

        -- DNI canonico incluye posibles identidades RUC10; nunca duplicar ni reemplazar un documento.
        SELECT @Coincidencias=COUNT(*),@Persona=MIN(persona_id)
        FROM org.Persona WITH (UPDLOCK,HOLDLOCK)
        WHERE documento_clave_desco=CONCAT('DNI:',@Dni) COLLATE Latin1_General_100_CI_AS;
        IF @Coincidencias>1 THROW 51606,N'Identidad DNI duplicada.',1;
        IF @Persona IS NULL
        BEGIN
            INSERT geo.Ubicacion(distrito_codigo,centro_poblado_id,referencia)
            VALUES(@Distrito,@Centro,CONCAT(N'Ubicacion declarada en padron APAPPSS 2026: ',@Lugar));
            SET @UbiPersona=CONVERT(BIGINT,SCOPE_IDENTITY());
            INSERT org.Persona(tipo_documento,numero_documento,nombres,apellido_paterno,apellido_materno,
                                telefono,ubicacion_id,tipo_persona,estado)
            VALUES('DNI',@Dni,@Nombres,@AP,@AM,@Tel,@UbiPersona,'NATURAL',1);
            SET @Persona=CONVERT(BIGINT,SCOPE_IDENTITY());
        END
        ELSE
        BEGIN
            -- No alterar identidades validadas ni datos de otras operaciones.
            IF NOT EXISTS (SELECT 1 FROM org.Persona WHERE persona_id=@Persona AND estado=1
                AND tipo_documento='DNI' AND numero_documento=@Dni AND tipo_persona='NATURAL'
                AND nombres COLLATE Latin1_General_100_CI_AI=@Nombres COLLATE Latin1_General_100_CI_AI
                AND apellido_paterno COLLATE Latin1_General_100_CI_AI=@AP COLLATE Latin1_General_100_CI_AI
                AND ISNULL(apellido_materno,N'') COLLATE Latin1_General_100_CI_AI=@AM COLLATE Latin1_General_100_CI_AI
                AND (NULLIF(TRIM(telefono),'') IS NULL OR telefono=@Tel))
                THROW 51606,N'Persona existente con datos distintos, inactiva o documento no DNI.',1;
            UPDATE org.Persona SET telefono=@Tel WHERE persona_id=@Persona AND NULLIF(TRIM(telefono),'') IS NULL;
            IF EXISTS (SELECT 1 FROM org.Persona WHERE persona_id=@Persona AND ubicacion_id IS NULL)
            BEGIN
                INSERT geo.Ubicacion(distrito_codigo,centro_poblado_id,referencia)
                VALUES(@Distrito,@Centro,CONCAT(N'Ubicacion declarada en padron APAPPSS 2026: ',@Lugar));
                SET @UbiPersona=CONVERT(BIGINT,SCOPE_IDENTITY());
                UPDATE org.Persona SET ubicacion_id=@UbiPersona WHERE persona_id=@Persona AND ubicacion_id IS NULL;
            END;
        END;
        IF NOT EXISTS (SELECT 1 FROM org.Socio WITH (UPDLOCK,HOLDLOCK) WHERE socio_id=@Persona)
            INSERT org.Socio(socio_id,fecha_alta,estado) VALUES(@Persona,@Hoy,1);
        IF NOT EXISTS (SELECT 1 FROM org.Socio WHERE socio_id=@Persona AND estado=1)
            THROW 51607,N'Socio existente inactivo; no se reactiva automaticamente.',1;
        IF EXISTS (SELECT 1 FROM org.SocioAsociacion WITH (UPDLOCK,HOLDLOCK)
            WHERE socio_id=@Persona AND estado=1 AND fecha_hasta IS NULL
            AND (asociacion_id<>@Asociacion OR situacion_membresia<>'ACTIVO' OR fecha_desde>@Hoy))
            THROW 51607,N'Membresia vigente incompatible; revisar antes de importar.',1;
        IF NOT EXISTS (SELECT 1 FROM org.SocioAsociacion WITH (UPDLOCK,HOLDLOCK)
            WHERE socio_id=@Persona AND asociacion_id=@Asociacion AND estado=1 AND fecha_hasta IS NULL
            AND situacion_membresia='ACTIVO' AND fecha_desde<=@Hoy)
        BEGIN
            WHILE 1=1
            BEGIN
                SET @Sec=NEXT VALUE FOR org.SQ_CodigoSocio;
                SET @Codigo='SOC-'+RIGHT(REPLICATE('0',12)+CONVERT(VARCHAR(20),@Sec),12);
                IF NOT EXISTS (SELECT 1 FROM org.SocioAsociacion WHERE asociacion_id=@Asociacion AND codigo_socio=@Codigo) BREAK;
            END;
            INSERT org.SocioAsociacion(socio_id,asociacion_id,codigo_socio,fecha_desde,fecha_hasta,situacion_membresia,estado)
            VALUES(@Persona,@Asociacion,@Codigo,@Hoy,NULL,'ACTIVO',1);
        END;

        -- Identidad de predio por persona/distrito/nombre. No fusionar predios de distintos socios.
        SELECT @Predio=predio_id FROM prod.PredioIdentidad WITH (UPDLOCK,HOLDLOCK)
        WHERE persona_id=@Persona AND distrito_codigo=@Distrito AND nombre_normalizado=UPPER(TRIM(@Lugar));
        -- Si hay otro predio asociado, el padron no permite saber si es el mismo. Fallar en vez de duplicar.
        IF EXISTS (SELECT 1 FROM prod.PredioTitularidad T WITH (UPDLOCK,HOLDLOCK)
            JOIN prod.Predio P ON P.predio_id=T.predio_id AND P.estado=1
            JOIN prod.PredioAmbito A ON A.predio_id=P.predio_id AND A.estado=1 AND A.uot_id=@Uot
            WHERE T.persona_id=@Persona AND T.estado=1 AND T.fecha_hasta IS NULL
            AND (@Predio IS NULL OR P.predio_id<>@Predio))
            THROW 51608,N'El socio ya tiene otro predio en la UOT; verificar identidad antes de crear.',1;
        SET @Obs=CONCAT(N'Padron oficial APAPPSS 2026; fila ',@Orden,N'; superficie original: ',@AreaOriginal,
                       N'; nombre provisional segun ubicacion; titular propietario confirmado; area cultivable por confirmar.');
        IF @Predio IS NULL
        BEGIN
            INSERT geo.Ubicacion(distrito_codigo,centro_poblado_id,referencia)
            VALUES(@Distrito,@Centro,@Lugar);
            SET @Ubi=CONVERT(BIGINT,SCOPE_IDENTITY());
            WHILE 1=1
            BEGIN
                SET @Sec=NEXT VALUE FOR prod.SQ_CodigoPredio;
                SET @Codigo='PRE-'+RIGHT(REPLICATE('0',12)+CONVERT(VARCHAR(20),@Sec),12);
                IF NOT EXISTS (SELECT 1 FROM prod.Predio WHERE codigo=@Codigo) BREAK;
            END;
            INSERT prod.Predio(codigo,nombre,ubicacion_id,fecha_registro,uot_id,estado)
            VALUES(@Codigo,@Lugar,@Ubi,@Hoy,@Uot,1);
            SET @Predio=CONVERT(BIGINT,SCOPE_IDENTITY());
            INSERT prod.PredioIdentidad(persona_id,distrito_codigo,nombre_normalizado,predio_id)
            VALUES(@Persona,@Distrito,UPPER(TRIM(@Lugar)),@Predio);
            INSERT prod.PredioAmbito(predio_id,uot_id,convenio_uot_organizacion_id,usuario_creacion_id)
            VALUES(@Predio,@Uot,@Convenio,NULL);
            INSERT prod.PredioVersion(predio_id,area_total_ha,observacion,fecha_desde)
            VALUES(@Predio,@Area,@Obs,@Hoy);
            INSERT prod.PredioTitularidad(predio_id,persona_id,socio_id,tipo_titularidad,porcentaje,fecha_desde,rol_titularidad)
            VALUES(@Predio,@Persona,@Persona,'PROPIETARIO',NULL,@Hoy,'PRINCIPAL');
        END
        ELSE
        BEGIN
            -- Reutilizar exclusivamente un predio consistente; no cambiar superficies, ubicaciones ni titularidad previa.
            IF NOT EXISTS (SELECT 1 FROM prod.Predio P JOIN geo.Ubicacion U ON U.ubicacion_id=P.ubicacion_id
                JOIN prod.PredioVersion V ON V.predio_id=P.predio_id AND V.estado=1 AND V.fecha_hasta IS NULL
                JOIN prod.PredioTitularidad T ON T.predio_id=P.predio_id AND T.estado=1 AND T.fecha_hasta IS NULL
                WHERE P.predio_id=@Predio AND P.estado=1 AND P.uot_id=@Uot AND P.nombre=@Lugar
                AND U.distrito_codigo=@Distrito AND U.centro_poblado_id=@Centro AND V.area_total_ha=@Area
                AND T.persona_id=@Persona AND T.socio_id=@Persona
                AND T.tipo_titularidad='PROPIETARIO' AND T.rol_titularidad='PRINCIPAL' AND T.fecha_desde<=@Hoy)
                THROW 51608,N'Predio existente no coincide con el padron.',1;
            IF EXISTS (SELECT 1 FROM prod.PredioTitularidad WHERE predio_id=@Predio AND estado=1 AND fecha_hasta IS NULL AND persona_id<>@Persona)
                THROW 51608,N'Predio existente tiene otros titulares; requiere revision.',1;
            IF NOT EXISTS (SELECT 1 FROM prod.PredioAmbito WITH (UPDLOCK,HOLDLOCK)
                WHERE predio_id=@Predio AND uot_id=@Uot AND convenio_uot_organizacion_id=@Convenio)
                INSERT prod.PredioAmbito(predio_id,uot_id,convenio_uot_organizacion_id,usuario_creacion_id)
                VALUES(@Predio,@Uot,@Convenio,NULL);
        END;
        -- Los triggers V639/V641 crean Productor y ProductorUOT al vincular el predio.
        IF NOT EXISTS (SELECT 1 FROM org.Productor WHERE persona_id=@Persona AND estado=1)
            THROW 51609,N'No existe productor activo asociado al predio.',1;
        IF NOT EXISTS (SELECT 1 FROM org.ProductorUOT WHERE persona_id=@Persona AND uot_id=@Uot AND estado=1 AND fecha_hasta IS NULL)
            THROW 51609,N'No existe productor activo en la UOT.',1;
        IF NOT EXISTS (SELECT 1 FROM prod.PredioAmbito WHERE predio_id=@Predio AND uot_id=@Uot
                       AND convenio_uot_organizacion_id=@Convenio AND estado=1)
            THROW 51609,N'Predio sin ambito APAPPSS activo.',1;
        INSERT @Resultado(orden,persona_id,predio_id) VALUES(@Orden,@Persona,@Predio);
        SET @Orden+=1;
    END;
    IF (SELECT COUNT(*) FROM @Resultado)<>50 THROW 51610,N'No se completaron los 50 socios y predios.',1;
    IF EXISTS (SELECT 1 FROM @Resultado R JOIN @Padron X ON X.orden=R.orden
        WHERE NOT EXISTS (SELECT 1 FROM prod.PredioVersion V WHERE V.predio_id=R.predio_id
            AND V.estado=1 AND V.fecha_hasta IS NULL AND V.area_total_ha=X.area_ha))
        THROW 51610,N'La superficie importada no coincide con el padron.',1;
    -- Verificar que cada socio sea el propietario y titular principal vigente de su predio.
    IF EXISTS (SELECT 1 FROM @Resultado R
        WHERE NOT EXISTS (SELECT 1 FROM prod.PredioTitularidad T
            WHERE T.predio_id=R.predio_id AND T.persona_id=R.persona_id
              AND T.socio_id=R.persona_id AND T.tipo_titularidad='PROPIETARIO'
              AND T.rol_titularidad='PRINCIPAL' AND T.estado=1
              AND T.fecha_desde<=@Hoy AND T.fecha_hasta IS NULL))
        THROW 51610,N'Un predio no tiene al socio como propietario principal vigente.',1;
    COMMIT TRANSACTION;
    SELECT COUNT(*) AS socios_procesados,COUNT(DISTINCT predio_id) AS predios_vinculados,
           SUM(X.area_ha) AS superficie_total_ha
    FROM @Resultado R JOIN @Padron X ON X.orden=R.orden;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
    DECLARE @Detalle NVARCHAR(2048)=LEFT(CONCAT(N'Padron APAPPSS V664. Fila ',COALESCE(CONVERT(VARCHAR(12),@Orden),'0'),
        N'. Error ',ERROR_NUMBER(),N': ',ERROR_MESSAGE()),2048);
    THROW 51699,@Detalle,1;
END CATCH;
