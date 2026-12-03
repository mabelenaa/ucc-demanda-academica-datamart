/* =====================================================================
   700_Procedimientos_Automatizacion.sql   (versión 700.v1, 03/12/2026)
   Procedimientos que ejecutan los trabajos del Agente SQL Server
   (ver 710_Trabajos_Agente_SQL.sql). Cada ejecución queda registrada en
   etl.BitacoraProceso (INICIADO / COMPLETADO / ERROR) (RF-12, RNF-05).

     etl.usp700_CargarDimensiones     Carga incremental de dimensiones
                                      (misma lógica que etl/110).
     etl.usp701_ActualizarPlanificacion
                                      Actualiza dimensiones, matrícula
                                      histórica y el plan del período
                                      siguiente (escenario PLAN_FINAL).
     etl.usp702_CerrarPeriodo         En la fecha de corte, guarda una
                                      sola vez el escenario OFICIAL del
                                      período, que ya no se reescribe.

   Configuración vigente: población AUTO, 1 bloque, progresión por ciclo,
   HIBRIDO_BRECHA con equivalencias 2, mínimo 3 y capacidad 30.
   Requisitos: database/100, etl/120, models/310_v5, 320 y 322_v3.
   SIAGES (REGISTRO) solo se lee. SQL Server 2016 (nivel 130).
   ===================================================================== */
USE DM_DemandaAcademica;
GO

/* ------------------------------------------------------------------ */
IF OBJECT_ID('etl.usp700_CargarDimensiones','P') IS NULL
  EXEC('CREATE PROCEDURE etl.usp700_CargarDimensiones AS RETURN 0;');
GO
ALTER PROCEDURE etl.usp700_CargarDimensiones
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @Bit bigint, @Antes int, @Despues int;
  INSERT etl.BitacoraProceso(NombreProceso, Estado) VALUES (N'700 Carga de dimensiones', N'INICIADO');
  SET @Bit = SCOPE_IDENTITY();
  SELECT @Antes = (SELECT COUNT(*) FROM dw.DimCarrera) + (SELECT COUNT(*) FROM dw.DimEstudiante)
                + (SELECT COUNT(*) FROM dw.DimPensum)  + (SELECT COUNT(*) FROM dw.DimAsignatura);
  BEGIN TRY
    BEGIN TRAN;
      INSERT dw.DimCarrera(CARRERAS_REL)
      SELECT DISTINCT LTRIM(RTRIM(r.CARRERAS_REL)) COLLATE DATABASE_DEFAULT
      FROM REGISTRO.dbo.REG_010A r
      WHERE LTRIM(RTRIM(r.SUCURSAL_REL)) = '01' AND TRY_CONVERT(int, r.TURNO_010) = 5
        AND NULLIF(LTRIM(RTRIM(r.CARRERAS_REL)), '') IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM dw.DimCarrera c WHERE c.CARRERAS_REL = LTRIM(RTRIM(r.CARRERAS_REL)) COLLATE DATABASE_DEFAULT);

      INSERT dw.DimEstudiante(ID_REL)
      SELECT DISTINCT LTRIM(RTRIM(r.ID_REL)) COLLATE DATABASE_DEFAULT
      FROM REGISTRO.dbo.REG_010A r
      WHERE LTRIM(RTRIM(r.SUCURSAL_REL)) = '01' AND TRY_CONVERT(int, r.TURNO_010) = 5
        AND NULLIF(LTRIM(RTRIM(r.ID_REL)), '') IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM dw.DimEstudiante e WHERE e.ID_REL = LTRIM(RTRIM(r.ID_REL)) COLLATE DATABASE_DEFAULT);

      INSERT dw.DimPensum(PENSUM_REL, CarreraKey)
      SELECT DISTINCT LTRIM(RTRIM(r.PENSUM_REL)) COLLATE DATABASE_DEFAULT, c.CarreraKey
      FROM REGISTRO.dbo.REG_010A r
      JOIN dw.DimCarrera c ON c.CARRERAS_REL = LTRIM(RTRIM(r.CARRERAS_REL)) COLLATE DATABASE_DEFAULT
      WHERE LTRIM(RTRIM(r.SUCURSAL_REL)) = '01' AND TRY_CONVERT(int, r.TURNO_010) = 5
        AND NULLIF(LTRIM(RTRIM(r.PENSUM_REL)), '') IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM dw.DimPensum p WHERE p.PENSUM_REL = LTRIM(RTRIM(r.PENSUM_REL)) COLLATE DATABASE_DEFAULT);

      INSERT dw.DimAsignatura(CLASE_REL)
      SELECT DISTINCT LTRIM(RTRIM(d.CLASE_REL)) COLLATE DATABASE_DEFAULT
      FROM REGISTRO.dbo.DETALLE_PENSUM d
      WHERE NULLIF(LTRIM(RTRIM(d.CLASE_REL)), '') IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM dw.DimAsignatura a WHERE a.CLASE_REL = LTRIM(RTRIM(d.CLASE_REL)) COLLATE DATABASE_DEFAULT);
    COMMIT;
    SELECT @Despues = (SELECT COUNT(*) FROM dw.DimCarrera) + (SELECT COUNT(*) FROM dw.DimEstudiante)
                    + (SELECT COUNT(*) FROM dw.DimPensum)  + (SELECT COUNT(*) FROM dw.DimAsignatura);
    UPDATE etl.BitacoraProceso SET FechaFin = SYSDATETIME(), Estado = N'COMPLETADO', FilasInsertadas = @Despues - @Antes
    WHERE BitacoraKey = @Bit;
  END TRY
  BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    UPDATE etl.BitacoraProceso SET FechaFin = SYSDATETIME(), Estado = N'ERROR', Mensaje = LEFT(ERROR_MESSAGE(), 2000)
    WHERE BitacoraKey = @Bit;
    THROW;
  END CATCH;
END;
GO

/* ------------------------------------------------------------------
   Período a planificar: el primer cuatrimestre del calendario que aún
   no ha iniciado; si no hay ninguno registrado, el último del calendario.
   ------------------------------------------------------------------ */
IF OBJECT_ID('etl.usp701_ActualizarPlanificacion','P') IS NULL
  EXEC('CREATE PROCEDURE etl.usp701_ActualizarPlanificacion AS RETURN 0;');
GO
ALTER PROCEDURE etl.usp701_ActualizarPlanificacion
  @PeriodoPlan int = NULL      -- NULL = período siguiente según el calendario
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @Bit bigint, @Hoy date = CAST(SYSDATETIME() AS date);

  IF @PeriodoPlan IS NULL
    SELECT TOP (1) @PeriodoPlan = PeriodoObjetivoKey FROM dw.vwCalendarioDiurnoV2
    WHERE EstadoCalendario = N'CALENDARIO_VALIDO' AND FechaInicioObjetivo > @Hoy
    ORDER BY OrdenCronologico;
  IF @PeriodoPlan IS NULL
    SELECT TOP (1) @PeriodoPlan = PeriodoObjetivoKey FROM dw.vwCalendarioDiurnoV2
    WHERE EstadoCalendario = N'CALENDARIO_VALIDO'
    ORDER BY OrdenCronologico DESC;
  IF @PeriodoPlan IS NULL THROW 67001, 'No hay períodos válidos en el calendario (dw.DimPeriodo).', 1;

  EXEC etl.usp700_CargarDimensiones;

  INSERT etl.BitacoraProceso(NombreProceso, Estado, Mensaje)
  VALUES (N'701 Actualización de la planificación', N'INICIADO', N'Período ' + CONVERT(nvarchar(12), @PeriodoPlan));
  SET @Bit = SCOPE_IDENTITY();
  BEGIN TRY
    EXEC etl.usp189_CargarMatriculaHistorica;
    EXEC etl.usp310_CalcularDemandaPotencialV2 @Escenario = 'PLAN_FINAL', @PeriodoKey = @PeriodoPlan,
         @Poblacion = 'AUTO', @BloquesProgresion = 1, @AlinearBloqueCiclo = 2;
    EXEC etl.usp311_DistribuirDemandaV2 @Escenario = 'PLAN_FINAL', @PeriodoKey = @PeriodoPlan,
         @MinimoGrupo = 3, @MaximoGrupo = 30;
    EXEC etl.usp322_PlanificarDosCapas @Escenario = 'PLAN_FINAL', @PeriodoKey = @PeriodoPlan,
         @Metodo = 'HIBRIDO_BRECHA', @UsarEquivalencias = 2, @MinimoGrupo = 3, @MaximoGrupo = 30,
         @MostrarResultados = 0, @Aplicar = 1;
    UPDATE etl.BitacoraProceso SET FechaFin = SYSDATETIME(), Estado = N'COMPLETADO',
           FilasInsertadas = (SELECT COUNT(*) FROM dw.PlanificacionDosCapas322
                              WHERE Escenario = 'PLAN_FINAL' AND PeriodoKey = @PeriodoPlan)
    WHERE BitacoraKey = @Bit;
  END TRY
  BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    UPDATE etl.BitacoraProceso SET FechaFin = SYSDATETIME(), Estado = N'ERROR', Mensaje = LEFT(ERROR_MESSAGE(), 2000)
    WHERE BitacoraKey = @Bit;
    THROW;
  END CATCH;
END;
GO

/* ------------------------------------------------------------------
   Cierre: cuando la fecha actual alcanza la fecha de corte del período
   siguiente, calcula UNA sola vez el escenario OFICIAL, que queda como
   referencia del período y no se reescribe en las ejecuciones diarias.
   Si ya existe o aún no es la fecha de corte, no hace nada.
   ------------------------------------------------------------------ */
IF OBJECT_ID('etl.usp702_CerrarPeriodo','P') IS NULL
  EXEC('CREATE PROCEDURE etl.usp702_CerrarPeriodo AS RETURN 0;');
GO
ALTER PROCEDURE etl.usp702_CerrarPeriodo
  @PeriodoPlan int = NULL,     -- NULL = período siguiente según el calendario
  @Forzar      bit = 0         -- 1 = recalcular el escenario OFICIAL aunque exista
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @Bit bigint, @Hoy date = CAST(SYSDATETIME() AS date), @Corte date;

  IF @PeriodoPlan IS NULL
    SELECT TOP (1) @PeriodoPlan = PeriodoObjetivoKey FROM dw.vwCalendarioDiurnoV2
    WHERE EstadoCalendario = N'CALENDARIO_VALIDO' AND FechaInicioObjetivo > @Hoy
    ORDER BY OrdenCronologico;
  IF @PeriodoPlan IS NULL BEGIN PRINT '702 - Sin período siguiente en el calendario; no se cierra.'; RETURN; END;

  SELECT @Corte = FechaCorteAcademica FROM dw.vwCalendarioDiurnoV2 WHERE PeriodoObjetivoKey = @PeriodoPlan;
  IF @Forzar = 0 AND (@Corte IS NULL OR @Hoy < @Corte)
  BEGIN PRINT '702 - Aún no es la fecha de corte; no se cierra.'; RETURN; END;
  IF @Forzar = 0 AND EXISTS (SELECT 1 FROM dw.EscenarioDemandaV2 WHERE Escenario = 'OFICIAL' AND PeriodoKey = @PeriodoPlan)
  BEGIN PRINT '702 - El período ya tiene escenario OFICIAL.'; RETURN; END;

  INSERT etl.BitacoraProceso(NombreProceso, Estado, Mensaje)
  VALUES (N'702 Cierre en fecha de corte', N'INICIADO', N'Período ' + CONVERT(nvarchar(12), @PeriodoPlan));
  SET @Bit = SCOPE_IDENTITY();
  BEGIN TRY
    EXEC etl.usp310_CalcularDemandaPotencialV2 @Escenario = 'OFICIAL', @PeriodoKey = @PeriodoPlan,
         @Poblacion = 'AUTO', @BloquesProgresion = 1, @AlinearBloqueCiclo = 2;
    EXEC etl.usp311_DistribuirDemandaV2 @Escenario = 'OFICIAL', @PeriodoKey = @PeriodoPlan,
         @MinimoGrupo = 3, @MaximoGrupo = 30;
    EXEC etl.usp322_PlanificarDosCapas @Escenario = 'OFICIAL', @PeriodoKey = @PeriodoPlan,
         @Metodo = 'HIBRIDO_BRECHA', @UsarEquivalencias = 2, @MinimoGrupo = 3, @MaximoGrupo = 30,
         @MostrarResultados = 0, @Aplicar = 1;
    UPDATE etl.BitacoraProceso SET FechaFin = SYSDATETIME(), Estado = N'COMPLETADO',
           FilasInsertadas = (SELECT COUNT(*) FROM dw.PlanificacionDosCapas322
                              WHERE Escenario = 'OFICIAL' AND PeriodoKey = @PeriodoPlan)
    WHERE BitacoraKey = @Bit;
  END TRY
  BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    UPDATE etl.BitacoraProceso SET FechaFin = SYSDATETIME(), Estado = N'ERROR', Mensaje = LEFT(ERROR_MESSAGE(), 2000)
    WHERE BitacoraKey = @Bit;
    THROW;
  END CATCH;
END;
GO

/* Prueba manual (opcional): ejecutar y revisar la bitácora
EXEC etl.usp701_ActualizarPlanificacion;
EXEC etl.usp702_CerrarPeriodo;
SELECT TOP (10) * FROM etl.BitacoraProceso ORDER BY BitacoraKey DESC;
*/
