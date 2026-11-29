IF OBJECT_ID(N'archivo.ColaEliminacionRemota', N'U') IS NULL
BEGIN
    CREATE TABLE archivo.ColaEliminacionRemota (
        clave_hash BINARY(32) NOT NULL PRIMARY KEY,
        clave NVARCHAR(900) NOT NULL,
        intentos INT NOT NULL DEFAULT (0),
        siguiente_utc DATETIME2(3) NOT NULL DEFAULT (SYSUTCDATETIME())
    );
END;
