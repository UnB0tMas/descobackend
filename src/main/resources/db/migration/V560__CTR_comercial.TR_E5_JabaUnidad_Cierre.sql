-- Definición vigente de comercial.TR_E5_JabaUnidad_Cierre (origen V525__CTR_comercial.TR_E5_JabaUnidad_Cierre.sql).
IF OBJECT_ID(N'[comercial].[TR_E5_JabaUnidad_Cierre]') IS NOT NULL
BEGIN
    DROP TRIGGER [comercial].[TR_E5_JabaUnidad_Cierre];
END;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
/******************************************************************************************************
' Nombre del Trigger       : comercial.TR_E5_JabaUnidad_Cierre
' Descripción            : Controla las condiciones de cierre de e5 jaba unidad cierre.
' Aplicativo / Módulo    : DESCO / comercial
*******************************************************************************************************/
CREATE TRIGGER comercial.TR_E5_JabaUnidad_Cierre
ON comercial.JabaUnidadE4 AFTER INSERT,UPDATE,DELETE AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM (SELECT jaba_asignacion_id FROM inserted UNION SELECT jaba_asignacion_id FROM deleted) X
 JOIN comercial.JabaAsignacion A ON A.jaba_asignacion_id=X.jaba_asignacion_id
 JOIN comercial.OperativoSocio OS ON OS.operativo_socio_id=A.operativo_socio_id
 JOIN comercial.OperativoVenta O ON O.operativo_venta_id=OS.operativo_venta_id
 JOIN comercial.CierreCampaniaE5 C ON C.campania_venta_id=O.campania_venta_id)
 THROW 51509,N'Las jabas de campañas cerradas son inmutables.',1;
END;
GO
