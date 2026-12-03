/* =====================================================================
   710_Trabajos_Agente_SQL.sql   (versión 710.v2, 03/12/2026)
   Crea el trabajo del Agente SQL Server del Data Mart (CP-08):

   DM_UCC - Actualizacion diaria       Diario a las 02:00
     Paso 1. Actualizar planificación  etl.usp701_ActualizarPlanificacion
             Carga dimensiones nuevas, consolida la matrícula y recalcula
             el plan del período siguiente (escenario PLAN_FINAL).
     Paso 2. Verificar cierre          etl.usp702_CerrarPeriodo
             Solo el día en que se alcanza la fecha de corte guarda una
             vez el escenario OFICIAL del período; los demás días termina
             sin cambios.
   Si el paso 1 falla, el trabajo se detiene y no ejecuta el paso 2.

   El horario es una propuesta de baja actividad; se ajusta con el área
   de Sistemas según la actividad de SIAGES (inciso 4.8.2).
   Idempotente: si el trabajo ya existe, no lo modifica.

   Requisitos:
   - automation/700_Procedimientos_Automatizacion.sql instalado.
   - Servicio Agente SQL Server en ejecución.
   - La cuenta del Agente (o la del propietario del trabajo) con lectura
     sobre REGISTRO y ejecución sobre el esquema etl de DM_DemandaAcademica.
   ===================================================================== */
USE msdb;
GO
DECLARE @Categoria sysname = N'Data Mart UCC',
        @Trabajo   sysname = N'DM_UCC - Actualizacion diaria',
        @Horario   sysname = N'DM_UCC - Diario 02:00';

IF NOT EXISTS (SELECT 1 FROM msdb.dbo.syscategories WHERE name = @Categoria AND category_class = 1)
  EXEC msdb.dbo.sp_add_category @class = N'JOB', @type = N'LOCAL', @name = @Categoria;

IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = @Trabajo)
BEGIN
  EXEC msdb.dbo.sp_add_job
       @job_name = @Trabajo,
       @enabled = 1,
       @category_name = @Categoria,
       @description = N'Paso 1: actualiza dimensiones, matrícula y el plan del período siguiente (PLAN_FINAL). Paso 2: en la fecha de corte guarda una vez el escenario OFICIAL. Cada ejecución se registra en etl.BitacoraProceso.';

  EXEC msdb.dbo.sp_add_jobstep
       @job_name = @Trabajo, @step_id = 1,
       @step_name = N'1. Actualizar planificacion',
       @subsystem = N'TSQL', @database_name = N'DM_DemandaAcademica',
       @command = N'EXEC etl.usp701_ActualizarPlanificacion;',
       @retry_attempts = 1, @retry_interval = 15,
       @on_success_action = 3,          -- ir al siguiente paso
       @on_fail_action = 2;             -- terminar con error

  EXEC msdb.dbo.sp_add_jobstep
       @job_name = @Trabajo, @step_id = 2,
       @step_name = N'2. Verificar cierre en fecha de corte',
       @subsystem = N'TSQL', @database_name = N'DM_DemandaAcademica',
       @command = N'EXEC etl.usp702_CerrarPeriodo;',
       @retry_attempts = 1, @retry_interval = 15,
       @on_success_action = 1,          -- terminar con éxito
       @on_fail_action = 2;

  IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysschedules WHERE name = @Horario)
    EXEC msdb.dbo.sp_add_schedule
         @schedule_name = @Horario,
         @freq_type = 4, @freq_interval = 1,     -- diario
         @active_start_time = 020000;            -- 02:00
  EXEC msdb.dbo.sp_attach_schedule @job_name = @Trabajo, @schedule_name = @Horario;
  EXEC msdb.dbo.sp_add_jobserver @job_name = @Trabajo, @server_name = N'(local)';
  PRINT '710 - Trabajo creado: ' + @Trabajo;
END
ELSE PRINT '710 - Ya existe: ' + @Trabajo + ' (sin cambios)';
GO

/* ------------------------- Verificación ------------------------------ */
SELECT j.name AS Trabajo, j.enabled AS Habilitado, st.step_id AS Paso, st.step_name AS NombrePaso,
       st.command AS Comando, s.name AS Programacion,
       STUFF(STUFF(RIGHT('000000' + CAST(s.active_start_time AS varchar(6)), 6), 5, 0, ':'), 3, 0, ':') AS HoraInicio
FROM msdb.dbo.sysjobs j
JOIN msdb.dbo.sysjobsteps st ON st.job_id = j.job_id
JOIN msdb.dbo.sysjobschedules js ON js.job_id = j.job_id
JOIN msdb.dbo.sysschedules s ON s.schedule_id = js.schedule_id
WHERE j.name = N'DM_UCC - Actualizacion diaria'
ORDER BY st.step_id;

/* Prueba (CP-08): ejecutar ahora y revisar la bitácora
EXEC msdb.dbo.sp_start_job @job_name = N'DM_UCC - Actualizacion diaria';
-- esperar a que termine y luego:
SELECT TOP (10) * FROM DM_DemandaAcademica.etl.BitacoraProceso ORDER BY BitacoraKey DESC;

Reversión:
EXEC msdb.dbo.sp_delete_job @job_name = N'DM_UCC - Actualizacion diaria';
*/
