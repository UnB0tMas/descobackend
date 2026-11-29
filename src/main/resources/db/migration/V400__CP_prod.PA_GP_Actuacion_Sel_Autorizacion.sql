-- Definición vigente de prod.PA_GP_Actuacion_Sel_Autorizacion (origen V776__CP_prod.PA_GP_Actuacion_Sel_Autorizacion.sql).
IF OBJECT_ID(N'[prod].[PA_GP_Actuacion_Sel_Autorizacion]') IS NOT NULL
BEGIN
    DROP PROCEDURE [prod].[PA_GP_Actuacion_Sel_Autorizacion];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Control de actuaciones productivas por sesión, UOT y predio.
CREATE PROCEDURE prod.PA_GP_Actuacion_Sel_Autorizacion
    @Sesion UNIQUEIDENTIFIER,
    @Usuario BIGINT,
    @Uot BIGINT,
    @Predio BIGINT,
    @Persona BIGINT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CASE WHEN @Persona IS NOT NULL THEN prod.FN_GP_PuedeActuarProductor(@Sesion, @Usuario, @Uot, @Persona)
        ELSE prod.FN_GP_PuedeActuar(@Sesion, @Usuario, @Uot, @Predio) END AS permitido;
END;
GO
