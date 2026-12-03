/* =====================================================================
   900_Reversion_v3.sql   (versión 900.v3, 03/12/2026; antes 319)
   Retira ÚNICAMENTE los objetos de cálculo creados por 310, 320, 322,
   327 y automation/700 (vistas, procedimientos y tablas de resultados v2).
   NO elimina los objetos base de 100 (dimensiones, matrícula histórica,
   bitácora) ni toca SIAGES.

   OPERACIÓN DESTRUCTIVA: elimina los resultados guardados (escenarios
   HIST_FINAL, PLAN_FINAL, piloto y evaluaciones). Antes de ejecutarla:
     1. Respaldar la base DM_DemandaAcademica (BACKUP DATABASE).
     2. Contar con autorización del área de Sistemas.
   Reinstalación: ejecutar de nuevo 310, 320, 322, 327 y 500.
   ===================================================================== */
USE DM_DemandaAcademica;
GO
/* Vistas de presentación */
IF OBJECT_ID('bi.vw327_PlanificacionCarrera','V')              IS NOT NULL DROP VIEW bi.vw327_PlanificacionCarrera;
IF OBJECT_ID('bi.vw322_PlanificacionDosCapas','V')             IS NOT NULL DROP VIEW bi.vw322_PlanificacionDosCapas;
IF OBJECT_ID('bi.vw311_ResumenEscenario','V')                  IS NOT NULL DROP VIEW bi.vw311_ResumenEscenario;
IF OBJECT_ID('bi.vw311_PlanificacionEscenarioAsignatura','V')  IS NOT NULL DROP VIEW bi.vw311_PlanificacionEscenarioAsignatura;
/* Procedimientos de automatización (antes, eliminar el trabajo del Agente: ver automation/710) */
IF OBJECT_ID('etl.usp702_CerrarPeriodo','P')                  IS NOT NULL DROP PROCEDURE etl.usp702_CerrarPeriodo;
IF OBJECT_ID('etl.usp701_ActualizarPlanificacion','P')         IS NOT NULL DROP PROCEDURE etl.usp701_ActualizarPlanificacion;
IF OBJECT_ID('etl.usp700_CargarDimensiones','P')               IS NOT NULL DROP PROCEDURE etl.usp700_CargarDimensiones;
/* Procedimientos */
IF OBJECT_ID('etl.usp322_PlanificarDosCapas','P')              IS NOT NULL DROP PROCEDURE etl.usp322_PlanificarDosCapas;
IF OBJECT_ID('etl.usp312_CompararV1V2','P')                    IS NOT NULL DROP PROCEDURE etl.usp312_CompararV1V2;
IF OBJECT_ID('etl.usp311_DistribuirDemandaV2','P')             IS NOT NULL DROP PROCEDURE etl.usp311_DistribuirDemandaV2;
IF OBJECT_ID('etl.usp310_CalcularDemandaPotencialV2','P')      IS NOT NULL DROP PROCEDURE etl.usp310_CalcularDemandaPotencialV2;
IF OBJECT_ID('etl.usp320_EvaluarPronosticosReferencia','P')    IS NOT NULL DROP PROCEDURE etl.usp320_EvaluarPronosticosReferencia;
/* Tablas de resultados */
IF OBJECT_ID('dw.PlanificacionDosCapas322','U')                IS NOT NULL DROP TABLE dw.PlanificacionDosCapas322;
IF OBJECT_ID('dw.AsignacionDemandaV2','U')                     IS NOT NULL DROP TABLE dw.AsignacionDemandaV2;
IF OBJECT_ID('dw.DemandaPotencialV2','U')                      IS NOT NULL DROP TABLE dw.DemandaPotencialV2;
IF OBJECT_ID('dw.EscenarioDemandaV2','U')                      IS NOT NULL DROP TABLE dw.EscenarioDemandaV2;
IF OBJECT_ID('dw.EvaluacionPronostico320','U')                 IS NOT NULL DROP TABLE dw.EvaluacionPronostico320;
/* Calendario v2 */
IF OBJECT_ID('dw.vwCalendarioDiurnoV2','V')                    IS NOT NULL DROP VIEW dw.vwCalendarioDiurnoV2;
GO
PRINT '900 - Objetos de cálculo retirados. Los objetos base de 100 se conservan.';
