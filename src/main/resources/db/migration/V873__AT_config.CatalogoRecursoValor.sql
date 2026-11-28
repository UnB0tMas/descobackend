-- Incorpora el metro al catálogo compartido sin cambiar unidades existentes.
IF NOT EXISTS (SELECT 1 FROM config.CatalogoRecursoValor WHERE catalogo='UNIDAD_MEDIDA' AND codigo='M')
BEGIN
    INSERT config.CatalogoRecursoValor(catalogo,codigo,nombre,descripcion,estado)
    VALUES('UNIDAD_MEDIDA','M',N'Metro',N'Unidad de longitud.',1);
END;
GO
