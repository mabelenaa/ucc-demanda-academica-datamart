/* =====================================================================
   326_Metricas_Error_Proyectada_v1.sql   (versión 326.v1, 01/12/2026)
   Propósito: completar la evaluación fuera de muestra de la demanda
   proyectada y de la medida para planificar con MAE, RMSE y cobertura,
   además de WAPE y sesgo, para las cuatro configuraciones que se
   comparan en la tesis (8 períodos, 2024-IC a 2026-IIC):
     1. SNAIVE_TENDENCIA, sin equivalencias   (proyectada de referencia)
     2. SNAIVE_TENDENCIA, tabla + nombre      (@UsarEquivalencias = 2)
     3. HIBRIDO_BRECHA,   sin equivalencias
     4. HIBRIDO_BRECHA,   tabla + nombre      (configuración vigente D-11)

   Definiciones (nivel período–asignatura, y = inscripción observada,
   F = demanda para planificar del método):
     MAE   = Σ|y − F| / n
     RMSE  = √[Σ(y − F)² / n]
     WAPE  = Σ|y − F| / Σy × 100
     Sesgo = (ΣF − Σy) / Σy × 100   (positivo = sobreestimación)
     Cobertura = inscripciones observadas en asignaturas con F > 0 / Σy × 100
   Universo común: la unión, por período, de las asignaturas que alguna de
   las cuatro configuraciones registró (F > 0, cupos > 0 o y observado).
   Una asignatura ausente en una configuración cuenta con F = 0. Así las
   cuatro configuraciones comparten el mismo n.

   Control: WAPE y sesgo deben reproducir 323.v3 (91,64 / 84,37 / 64,80 /
   61,21 % y −1,37 %).

   Efecto sobre la base de datos:
   - REGISTRO (SIAGES): solo lectura (usp322 lee EQUIVALENCIA_ASIGNATURA).
   - dw.PlanificacionDosCapas322, escenario HIST_FINAL, períodos 37–47:
     usp322 los reescribe en cada corrida. El script guarda antes una copia
     exacta y la restaura al final (también si ocurre un error), y verifica
     la restauración con conteo y suma de comprobación. El escenario
     PLAN_FINAL (período 48) no se toca.
   - No crea ni modifica objetos permanentes.
   Requisitos: 322_Planificacion_DosCapas_v3.sql y 324 ejecutados.
   SQL Server 2016 (nivel de compatibilidad 130).
   ===================================================================== */
USE DM_DemandaAcademica;
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID('tempdb..#Snap') IS NOT NULL DROP TABLE #Snap;
IF OBJECT_ID('tempdb..#Det')  IS NOT NULL DROP TABLE #Det;
IF OBJECT_ID('tempdb..#Cfg')  IS NOT NULL DROP TABLE #Cfg;

/* --------------------------------------------------------------------
   326.0  Copia de seguridad del estado vigente (HIST_FINAL, 37–47)
   -------------------------------------------------------------------- */
SELECT *
INTO #Snap
FROM dw.PlanificacionDosCapas322
WHERE Escenario = 'HIST_FINAL'
  AND PeriodoKey IN (37, 38, 39, 41, 42, 43, 46, 47);

DECLARE @FilasSnap int = (SELECT COUNT(*) FROM #Snap);
DECLARE @HuellaSnap int =
  (SELECT CHECKSUM_AGG(BINARY_CHECKSUM(Escenario, PeriodoKey, AsignaturaKey, Metodo, DemandaPotencial,
                                       DemandaProyectada, DemandaPlanificar, CuposPlanificados,
                                       GruposPlanificados, CuposAsignadosConocidos, CuposReserva,
                                       RealObservado, FactorTendencia, FechaCalculo))
   FROM #Snap);

PRINT '326.0 - Copia de seguridad de HIST_FINAL (períodos 37-47)';
SELECT @FilasSnap AS FilasRespaldadas, @HuellaSnap AS HuellaRespaldo,
       (SELECT COUNT(DISTINCT PeriodoKey) FROM #Snap) AS PeriodosRespaldados,
       (SELECT MIN(Metodo) FROM #Snap) AS MetodoVigente;

IF @FilasSnap = 0 OR (SELECT COUNT(DISTINCT PeriodoKey) FROM #Snap) <> 8
  THROW 63601, 'HIST_FINAL no tiene los 8 períodos; ejecute 324 antes de este script.', 1;

/* --------------------------------------------------------------------
   326.1  Ejecución de las cuatro configuraciones y captura del detalle
   -------------------------------------------------------------------- */
CREATE TABLE #Cfg(Orden tinyint PRIMARY KEY, Metodo varchar(30) NOT NULL, Equivalencias tinyint NOT NULL,
                  Configuracion varchar(60) NOT NULL);
INSERT #Cfg VALUES
 (1, 'SNAIVE_TENDENCIA', 0, 'Proyectada de referencia'),
 (2, 'SNAIVE_TENDENCIA', 2, 'Proyectada + equivalencias'),
 (3, 'HIBRIDO_BRECHA',   0, 'Híbrido'),
 (4, 'HIBRIDO_BRECHA',   2, 'Híbrido + equivalencias (seleccionado)');

CREATE TABLE #Det(Orden tinyint NOT NULL, PeriodoKey int NOT NULL, AsignaturaKey int NOT NULL,
                  y float NOT NULL, F float NOT NULL,
                  PRIMARY KEY (Orden, PeriodoKey, AsignaturaKey));

BEGIN TRY
  DECLARE @P int, @O tinyint, @M varchar(30), @E tinyint;
  DECLARE cur CURSOR LOCAL FAST_FORWARD FOR
    SELECT p.v, c.Orden, c.Metodo, c.Equivalencias
    FROM (VALUES (37),(38),(39),(41),(42),(43),(46),(47)) p(v)
    CROSS JOIN #Cfg c
    ORDER BY p.v, c.Orden;
  OPEN cur; FETCH NEXT FROM cur INTO @P, @O, @M, @E;
  WHILE @@FETCH_STATUS = 0
  BEGIN
    EXEC etl.usp322_PlanificarDosCapas @Escenario = 'HIST_FINAL', @PeriodoKey = @P, @Metodo = @M,
         @UsarEquivalencias = @E, @MostrarResultados = 0, @Aplicar = 1;
    INSERT #Det(Orden, PeriodoKey, AsignaturaKey, y, F)
    SELECT @O, @P, AsignaturaKey, CAST(ISNULL(RealObservado, 0) AS float), CAST(DemandaPlanificar AS float)
    FROM dw.PlanificacionDosCapas322
    WHERE Escenario = 'HIST_FINAL' AND PeriodoKey = @P;
    FETCH NEXT FROM cur INTO @P, @O, @M, @E;
  END;
  CLOSE cur; DEALLOCATE cur;
END TRY
BEGIN CATCH
  IF CURSOR_STATUS('local', 'cur') >= 0 BEGIN CLOSE cur; DEALLOCATE cur; END;
  /* Restauración ante error */
  BEGIN TRAN;
    DELETE FROM dw.PlanificacionDosCapas322
    WHERE Escenario = 'HIST_FINAL' AND PeriodoKey IN (37, 38, 39, 41, 42, 43, 46, 47);
    INSERT dw.PlanificacionDosCapas322 SELECT * FROM #Snap;
  COMMIT;
  PRINT '326 - Error durante la evaluación; HIST_FINAL restaurado desde la copia.';
  THROW;
END CATCH;

/* --------------------------------------------------------------------
   326.2  Restauración del estado vigente y verificación
   -------------------------------------------------------------------- */
BEGIN TRAN;
  DELETE FROM dw.PlanificacionDosCapas322
  WHERE Escenario = 'HIST_FINAL' AND PeriodoKey IN (37, 38, 39, 41, 42, 43, 46, 47);
  INSERT dw.PlanificacionDosCapas322 SELECT * FROM #Snap;
COMMIT;

PRINT '326.2 - Verificación de la restauración (debe coincidir con 326.0)';
SELECT COUNT(*) AS FilasRestauradas,
       CHECKSUM_AGG(BINARY_CHECKSUM(Escenario, PeriodoKey, AsignaturaKey, Metodo, DemandaPotencial,
                                    DemandaProyectada, DemandaPlanificar, CuposPlanificados,
                                    GruposPlanificados, CuposAsignadosConocidos, CuposReserva,
                                    RealObservado, FactorTendencia, FechaCalculo)) AS HuellaRestaurada,
       CASE WHEN COUNT(*) = @FilasSnap
             AND CHECKSUM_AGG(BINARY_CHECKSUM(Escenario, PeriodoKey, AsignaturaKey, Metodo, DemandaPotencial,
                                    DemandaProyectada, DemandaPlanificar, CuposPlanificados,
                                    GruposPlanificados, CuposAsignadosConocidos, CuposReserva,
                                    RealObservado, FactorTendencia, FechaCalculo)) = @HuellaSnap
            THEN 'RESTAURADO' ELSE 'REVISAR' END AS Estado
FROM dw.PlanificacionDosCapas322
WHERE Escenario = 'HIST_FINAL' AND PeriodoKey IN (37, 38, 39, 41, 42, 43, 46, 47);

/* --------------------------------------------------------------------
   Universo común: período–asignatura presente en alguna configuración
   -------------------------------------------------------------------- */
;WITH U AS (
  SELECT PeriodoKey, AsignaturaKey, MAX(y) AS y
  FROM #Det GROUP BY PeriodoKey, AsignaturaKey
)
SELECT c.Orden, c.Configuracion, u.PeriodoKey, u.AsignaturaKey, u.y, ISNULL(d.F, 0) AS F
INTO #Eval
FROM U u
CROSS JOIN #Cfg c
LEFT JOIN #Det d ON d.Orden = c.Orden AND d.PeriodoKey = u.PeriodoKey AND d.AsignaturaKey = u.AsignaturaKey;

/* --------------------------------------------------------------------
   326.A  Métricas agregadas (8 períodos, nivel asignatura)
   -------------------------------------------------------------------- */
PRINT '326.A - Métricas de error por configuración (8 períodos, nivel asignatura)';
SELECT Orden, Configuracion,
       COUNT(*) AS n_PeriodoAsignatura,
       CAST(SUM(y) AS int) AS InscripcionesObservadas,
       CAST(SUM(F) AS decimal(18,1)) AS DemandaPlanificar,
       CAST(SUM(ABS(y - F)) / COUNT(*) AS decimal(18,2)) AS MAE,
       CAST(SQRT(SUM(SQUARE(y - F)) / COUNT(*)) AS decimal(18,2)) AS RMSE,
       CAST(100.0 * SUM(ABS(y - F)) / NULLIF(SUM(y), 0) AS decimal(9,2)) AS WAPE_Pct,
       CAST(100.0 * (SUM(F) - SUM(y)) / NULLIF(SUM(y), 0) AS decimal(9,2)) AS Sesgo_Pct,
       SUM(CASE WHEN F = 0 AND y > 0 THEN 1 ELSE 0 END) AS AsignaturasSinEstimacion,
       CAST(SUM(CASE WHEN F = 0 THEN y ELSE 0 END) AS int) AS InscripcionesSinEstimacion,
       CAST(100.0 * SUM(CASE WHEN F > 0 THEN y ELSE 0 END) / NULLIF(SUM(y), 0) AS decimal(9,2)) AS Cobertura_Pct
FROM #Eval
GROUP BY Orden, Configuracion
ORDER BY Orden;

/* --------------------------------------------------------------------
   326.B  MAE y WAPE por período
   -------------------------------------------------------------------- */
PRINT '326.B - MAE y WAPE por período';
SELECT e.PeriodoKey, d.PERIODO_REL AS CodigoPeriodo, e.Orden, e.Configuracion,
       COUNT(*) AS n,
       CAST(SUM(ABS(e.y - e.F)) / COUNT(*) AS decimal(18,2)) AS MAE,
       CAST(SQRT(SUM(SQUARE(e.y - e.F)) / COUNT(*)) AS decimal(18,2)) AS RMSE,
       CAST(100.0 * SUM(ABS(e.y - e.F)) / NULLIF(SUM(e.y), 0) AS decimal(9,2)) AS WAPE_Pct
FROM #Eval e
JOIN dw.DimPeriodo d ON d.PeriodoKey = e.PeriodoKey
GROUP BY e.PeriodoKey, d.PERIODO_REL, e.Orden, e.Configuracion
ORDER BY e.PeriodoKey, e.Orden;

/* --------------------------------------------------------------------
   326.C  Períodos en que la configuración seleccionada tiene menor MAE
          que la proyectada de referencia
   -------------------------------------------------------------------- */
PRINT '326.C - Comparación por período: seleccionada (4) frente a referencia (1)';
;WITH M AS (
  SELECT PeriodoKey, Orden, SUM(ABS(y - F)) / COUNT(*) AS MAE
  FROM #Eval WHERE Orden IN (1, 4) GROUP BY PeriodoKey, Orden
)
SELECT COUNT(*) AS Periodos,
       SUM(CASE WHEN s.MAE < r.MAE THEN 1 ELSE 0 END) AS PeriodosMenorMAE_Seleccionada,
       CAST(AVG(r.MAE - s.MAE) AS decimal(18,2)) AS ReduccionMediaMAE
FROM M r JOIN M s ON s.PeriodoKey = r.PeriodoKey AND r.Orden = 1 AND s.Orden = 4;

DROP TABLE #Eval;
DROP TABLE #Det;
DROP TABLE #Cfg;
DROP TABLE #Snap;
