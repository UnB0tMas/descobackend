-- Definición vigente de prod.FN_GP_PuedeActuarProductor (origen V864__AF_prod.FN_GP_PuedeActuarProductor.sql).
IF OBJECT_ID(N'[prod].[FN_GP_PuedeActuarProductor]') IS NOT NULL
BEGIN
    DROP FUNCTION [prod].[FN_GP_PuedeActuarProductor];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
-- Control de actuaciones productivas por sesión, UOT y predio.
CREATE FUNCTION prod.FN_GP_PuedeActuarProductor
(
    @Sesion UNIQUEIDENTIFIER,
    @Usuario BIGINT,
    @Uot BIGINT,
    @Persona BIGINT
)
RETURNS BIT
AS
BEGIN
    IF NOT EXISTS (SELECT 1 FROM org.ProductorUOT PU
        JOIN org.Productor PR ON PR.persona_id = PU.persona_id AND PR.estado = 1
        WHERE PU.persona_id = @Persona AND PU.uot_id = @Uot AND PU.estado = 1 AND PU.fecha_hasta IS NULL)
        RETURN 0;
    IF prod.FN_GP_PuedeActuar(@Sesion, @Usuario, @Uot, NULL) = 1 RETURN 1;
    IF EXISTS (SELECT 1 FROM campo.SalidaE2 E
        JOIN campo.SalidaDestinoE2 D ON D.salida_campo_id=E.salida_campo_id
        JOIN campo.SalidaParticipante SP ON SP.salida_campo_id=E.salida_campo_id AND SP.estado=1
        JOIN seg.Usuario U ON U.usuario_id=@Usuario AND U.persona_id=SP.empleado_id
        JOIN campo.SalidaVisitaE2 X ON X.destino_id=D.destino_id
        JOIN campo.VisitaTecnica V ON V.visita_tecnica_id=X.visita_tecnica_id AND V.estado=1 AND V.estado_proceso='INICIADA'
        WHERE E.uot_id=@Uot AND E.convenio_id IS NULL AND E.estado='EN_EJECUCION'
          AND D.titular_autorizado_id=@Persona AND V.fecha_hora_fin IS NULL
          AND prod.FN_GP_PuedeActuar(@Sesion,@Usuario,@Uot,D.predio_id)=1)
        RETURN 1;
    RETURN 0;
END;
GO
