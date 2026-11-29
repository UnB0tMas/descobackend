-- Definición vigente de sanidad.TR_E3_TratamientoInmutable (origen V615__CTR_sanidad.TR_E3_TratamientoInmutable.sql).
IF OBJECT_ID(N'[sanidad].[TR_E3_TratamientoInmutable]') IS NOT NULL
BEGIN
    DROP TRIGGER [sanidad].[TR_E3_TratamientoInmutable];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del Trigger       : sanidad.TR_E3_TratamientoInmutable
' Descripción            : Protege la integridad de e3 tratamiento inmutable ante cambios no permitidos.
' Aplicativo / Módulo    : DESCO / sanidad
*******************************************************************************************************/
CREATE TRIGGER sanidad.TR_E3_TratamientoInmutable
ON sanidad.TratamientoPlantaE3 AFTER UPDATE,DELETE
AS
BEGIN
 SET NOCOUNT ON;
 THROW 51184,N'Los tratamientos son inmutables.',1;
END;
GO
