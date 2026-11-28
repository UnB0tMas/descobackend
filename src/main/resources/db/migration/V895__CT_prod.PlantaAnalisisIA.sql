IF OBJECT_ID(N'[prod].[PlantaAnalisisIA]', N'U') IS NOT NULL
    DROP TABLE [prod].[PlantaAnalisisIA];
GO
-- Conserva la evaluación revisada y el informe original de IA, sin alterar los episodios clínicos.
CREATE TABLE [prod].[PlantaAnalisisIA]
(
    analisis_id CHAR(32) NOT NULL CONSTRAINT PK_PlantaAnalisisIA PRIMARY KEY,
    planta_id BIGINT NOT NULL CONSTRAINT FK_PlantaAnalisisIA_Planta REFERENCES prod.PlantaPaltaE3(planta_id),
    usuario_id BIGINT NOT NULL CONSTRAINT FK_PlantaAnalisisIA_Usuario REFERENCES seg.Usuario(usuario_id),
    modo VARCHAR(12) NOT NULL CONSTRAINT CK_PlantaAnalisisIA_Modo CHECK (modo IN ('general','hojas','tallos','frutos')),
    informe NVARCHAR(MAX) NOT NULL CONSTRAINT CK_PlantaAnalisisIA_Informe CHECK (ISJSON(informe) = 1),
    resultado NVARCHAR(MAX) NOT NULL CONSTRAINT CK_PlantaAnalisisIA_Resultado CHECK (DATALENGTH(resultado) BETWEEN 2 AND 24000),
    hash_peticion VARBINARY(32) NOT NULL,
    correlacion_id UNIQUEIDENTIFIER NULL,
    clave_idempotencia UNIQUEIDENTIFIER NOT NULL,
    fecha_registro DATETIME2(0) NOT NULL CONSTRAINT DF_PlantaAnalisisIA_Fecha DEFAULT SYSUTCDATETIME(),
    INDEX IX_PlantaAnalisisIA_Planta_Fecha (planta_id, fecha_registro DESC)
);
GO
