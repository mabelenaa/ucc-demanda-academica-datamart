/* =====================================================================
   000_Instalacion.sql   (versión 000.v1, 03/12/2026)
   Instala y ejecuta el Data Mart en el orden correcto.

   EJECUTAR EN MODO SQLCMD:
     SSMS: menú Consulta → Modo SQLCMD.  O bien, por consola:
     sqlcmd -S <servidor> -E -i deployment\000_Instalacion.sql -v RepoPath="C:\ruta\DataMart_UCC"

   Requisitos: base DM_DemandaAcademica creada (nivel de compatibilidad
   130) y acceso de solo lectura a la base REGISTRO (SIAGES).
   ===================================================================== */
:setvar RepoPath "C:\DataMart_UCC"
:on error exit

PRINT '1/11 database/100_Estructura_Base';
:r $(RepoPath)\database\100_Estructura_Base.sql
PRINT '2/11 etl/110_Carga_Dimensiones';
:r $(RepoPath)\etl\110_Carga_Dimensiones.sql
PRINT '3/11 etl/120_Matricula_Historica';
:r $(RepoPath)\etl\120_Matricula_Historica.sql
PRINT '4/11 models/310_ReglasAcademicas_v5';
:r $(RepoPath)\models\310_ReglasAcademicas_v5.sql
PRINT '5/11 models/320_EvaluacionPronosticos_Referencia_v1';
:r $(RepoPath)\models\320_EvaluacionPronosticos_Referencia_v1.sql
PRINT '6/11 models/322_Planificacion_DosCapas_v3';
:r $(RepoPath)\models\322_Planificacion_DosCapas_v3.sql
PRINT '7/11 superset/327_Vista_Planificacion_Carrera_v1';
:r $(RepoPath)\superset\327_Vista_Planificacion_Carrera_v1.sql
PRINT '8/11 etl/500_Orquestacion_Calculo';
:r $(RepoPath)\etl\500_Orquestacion_Calculo.sql
PRINT '9/11 automation/700_Procedimientos_Automatizacion';
:r $(RepoPath)\automation\700_Procedimientos_Automatizacion.sql
PRINT '10/11 automation/710_Trabajos_Agente_SQL';
:r $(RepoPath)\automation\710_Trabajos_Agente_SQL.sql
PRINT '11/11 Instalación terminada. Revise la bitácora 500.8a: todas las filas deben decir OK.';
/* Después: superset/400 y 401 (vistas del tablero). */
