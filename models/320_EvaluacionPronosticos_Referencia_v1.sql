/* =====================================================================
   320_EvaluacionPronosticos_Referencia.sql   (versión 320.v1)
   Proyecto: Data Mart UCC Managua

   PROPÓSITO
   Evaluación temporal fuera de muestra, reproducible y con el mismo
   universo para todos los métodos, de modelos de referencia de la
   demanda proyectada. Sirve como línea base para contrastar el modelo
   de transiciones (229) cuando se disponga de sus scripts 226-228.

   MÉTODOS (horizonte de 1 cuatrimestre; solo información anterior a T)
   NAIVE              y(T-1)
   SNAIVE             y(T-3)  mismo cuatrimestre del año anterior
   MA3                promedio de y(T-1), y(T-2), y(T-3)
   SNAIVE_TENDENCIA   y(T-3) x [Total(T-1) / Total(T-4)]  (factor global
                      interanual del alcance evaluado)

   UNIVERSO (idéntico para todos los métodos)
   Pares carrera-asignatura con al menos una inscripción entre T-3 y T.
   La ausencia de inscripción se registra como 0. Limitación: no se
   distingue "sin oferta" de "oferta sin matrícula" (RN-14).

   MÉTRICAS: MAE, RMSE, WAPE = 100*Σ|e|/Σy, Sesgo % = 100*(ΣF-Σy)/Σy
   (positivo = sobreestimación). Tres niveles: carrera-asignatura,
   asignatura (unidad de apertura de grupos) y total del período.

   Fuente: dw.MatriculaHistorica189. Crea objetos NUEVOS; no modifica
   objetos existentes. Compatible con SQL Server 2016 (nivel 130).
   ===================================================================== */
USE DM_DemandaAcademica;
GO
IF OBJECT_ID('dw.EvaluacionPronostico320','U') IS NULL
CREATE TABLE dw.EvaluacionPronostico320(
  Escenario          varchar(40)   NOT NULL,
  Metodo             varchar(30)   NOT NULL,
  PeriodoObjetivoKey int           NOT NULL,
  CarreraKey         int           NOT NULL,
  AsignaturaKey      int           NOT NULL,
  Real               int           NOT NULL,
  Pronostico         decimal(18,4) NOT NULL,
  FechaCalculo       datetime2(0)  NOT NULL CONSTRAINT DF_EP320_Fecha DEFAULT SYSDATETIME(),
  CONSTRAINT PK_EvaluacionPronostico320 PRIMARY KEY (Escenario, Metodo, PeriodoObjetivoKey, CarreraKey, AsignaturaKey)
);
GO
IF OBJECT_ID('etl.usp320_EvaluarPronosticosReferencia','P') IS NULL
  EXEC('CREATE PROCEDURE etl.usp320_EvaluarPronosticosReferencia AS RETURN 0;');
GO
ALTER PROCEDURE etl.usp320_EvaluarPronosticosReferencia
  @Escenario         varchar(40),
  @PeriodosEvaluados int = 6,
  @PeriodoHastaKey   int = NULL,           -- último período objetivo; NULL = último con datos
  @Carreras          nvarchar(1000) = NULL, -- códigos CARRERAS_REL separados por coma; NULL = todas
  @Aplicar           bit = 1
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF @PeriodosEvaluados NOT BETWEEN 1 AND 15 THROW 63301, '@PeriodosEvaluados debe estar entre 1 y 15.', 1;

  /* Índice calendario: 3 cuatrimestres regulares por año (mismo criterio que usp225) */
  SELECT p.PeriodoKey, p.PERIODO_REL, 3 * YEAR(p.FechaInicio) + s.t AS Indice
  INTO #Cal
  FROM dw.DimPeriodo p
  CROSS APPLY (VALUES (UPPER(LTRIM(RTRIM(p.PERIODO_REL))))) c(codigo)
  CROSS APPLY (VALUES (CASE WHEN c.codigo LIKE '%IIIC%' OR c.codigo LIKE '%III-DIURNO' THEN 3
                            WHEN c.codigo LIKE '%IIC%'  OR c.codigo LIKE '%II-DIURNO'  THEN 2
                            WHEN c.codigo LIKE '%IC%'   OR c.codigo LIKE '%I-DIURNO'   THEN 1 END)) s(t)
  WHERE c.codigo LIKE '%DIURNO' AND c.codigo NOT LIKE '%PG%' AND s.t IS NOT NULL
    AND p.FechaInicio IS NOT NULL
    AND EXISTS (SELECT 1 FROM dw.MatriculaHistorica189 m WHERE m.PeriodoKey = p.PeriodoKey);
  IF EXISTS (SELECT 1 FROM #Cal GROUP BY Indice HAVING COUNT(*) > 1)
    THROW 63302, 'Dos períodos comparten la misma posición del calendario; revise DimPeriodo.', 1;

  CREATE TABLE #Filtro(CARRERAS_REL nvarchar(50) COLLATE DATABASE_DEFAULT PRIMARY KEY);
  IF @Carreras IS NOT NULL
    INSERT #Filtro SELECT DISTINCT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Carreras, ',') WHERE LTRIM(RTRIM(value)) <> '';

  SELECT c.Indice, m.CarreraKey, m.AsignaturaKey, COUNT(*) AS n
  INTO #Obs
  FROM dw.MatriculaHistorica189 m
  JOIN #Cal c ON c.PeriodoKey = m.PeriodoKey
  JOIN dw.DimCarrera k ON k.CarreraKey = m.CarreraKey
  WHERE m.CarreraKey IS NOT NULL
    AND (@Carreras IS NULL OR EXISTS (SELECT 1 FROM #Filtro f WHERE f.CARRERAS_REL = k.CARRERAS_REL))
  GROUP BY c.Indice, m.CarreraKey, m.AsignaturaKey;
  CREATE UNIQUE CLUSTERED INDEX IX_Obs ON #Obs(CarreraKey, AsignaturaKey, Indice);

  DECLARE @IndiceHasta int = ISNULL((SELECT Indice FROM #Cal WHERE PeriodoKey = @PeriodoHastaKey),
                                    (SELECT MAX(Indice) FROM #Obs));
  IF @IndiceHasta IS NULL THROW 63303, 'No hay historia para el alcance indicado.', 1;

  /* Objetivos: requieren los 4 cuatrimestres previos en el calendario */
  SELECT TOP (@PeriodosEvaluados) c.Indice, c.PeriodoKey, c.PERIODO_REL
  INTO #Objetivos
  FROM #Cal c
  WHERE c.Indice <= @IndiceHasta
    AND (SELECT COUNT(*) FROM #Cal x WHERE x.Indice BETWEEN c.Indice - 4 AND c.Indice - 1) = 4
  ORDER BY c.Indice DESC;

  ;WITH U AS (
    SELECT DISTINCT t.Indice AS T, o.CarreraKey, o.AsignaturaKey
    FROM #Objetivos t JOIN #Obs o ON o.Indice BETWEEN t.Indice - 3 AND t.Indice
  )
  SELECT u.T, u.CarreraKey, u.AsignaturaKey,
         ISNULL(MAX(CASE WHEN o.Indice = u.T     THEN o.n END), 0) AS Y,
         ISNULL(MAX(CASE WHEN o.Indice = u.T - 1 THEN o.n END), 0) AS L1,
         ISNULL(MAX(CASE WHEN o.Indice = u.T - 2 THEN o.n END), 0) AS L2,
         ISNULL(MAX(CASE WHEN o.Indice = u.T - 3 THEN o.n END), 0) AS L3
  INTO #Lag
  FROM U u
  LEFT JOIN #Obs o ON o.CarreraKey = u.CarreraKey AND o.AsignaturaKey = u.AsignaturaKey
                  AND o.Indice BETWEEN u.T - 3 AND u.T
  GROUP BY u.T, u.CarreraKey, u.AsignaturaKey;

  SELECT t.Indice AS T,
         CAST(SUM(CASE WHEN o.Indice = t.Indice - 1 THEN o.n ELSE 0 END) AS float)
         / NULLIF(SUM(CASE WHEN o.Indice = t.Indice - 4 THEN o.n ELSE 0 END), 0) AS Factor
  INTO #Factor
  FROM #Objetivos t JOIN #Obs o ON o.Indice IN (t.Indice - 1, t.Indice - 4)
  GROUP BY t.Indice;

  SELECT t.PeriodoKey AS PeriodoObjetivoKey, l.CarreraKey, l.AsignaturaKey, l.Y AS Real, v.Metodo,
         CAST(v.F AS decimal(18,4)) AS Pronostico
  INTO #Pred
  FROM #Lag l
  JOIN #Objetivos t ON t.Indice = l.T
  LEFT JOIN #Factor f ON f.T = l.T
  CROSS APPLY (VALUES ('NAIVE', CAST(l.L1 AS float)),
                      ('SNAIVE', CAST(l.L3 AS float)),
                      ('MA3', (l.L1 + l.L2 + l.L3) / 3.0),
                      ('SNAIVE_TENDENCIA', l.L3 * ISNULL(f.Factor, 1.0))) v(Metodo, F);

  IF @Aplicar = 1
  BEGIN
    BEGIN TRAN;
      DELETE FROM dw.EvaluacionPronostico320 WHERE Escenario = @Escenario;
      INSERT dw.EvaluacionPronostico320(Escenario, Metodo, PeriodoObjetivoKey, CarreraKey, AsignaturaKey, Real, Pronostico)
      SELECT @Escenario, Metodo, PeriodoObjetivoKey, CarreraKey, AsignaturaKey, Real, Pronostico FROM #Pred;
    COMMIT;
  END;

  PRINT '320.A - Períodos evaluados y factor interanual';
  SELECT t.PeriodoKey, t.PERIODO_REL, f.Factor AS FactorTendencia,
         (SELECT COUNT(*) FROM #Lag l WHERE l.T = t.Indice) AS ParesEvaluados,
         (SELECT SUM(Y) FROM #Lag l WHERE l.T = t.Indice) AS InscripcionesReales
  FROM #Objetivos t LEFT JOIN #Factor f ON f.T = t.Indice ORDER BY t.Indice;

  PRINT '320.B - Métricas por nivel y método (todos los períodos evaluados)';
  ;WITH N1 AS (
    SELECT 'CARRERA_ASIGNATURA' AS Nivel, Metodo, CAST(Real AS float) AS R, CAST(Pronostico AS float) AS F FROM #Pred
  ), N2 AS (
    SELECT 'ASIGNATURA' AS Nivel, Metodo, SUM(CAST(Real AS float)) AS R, SUM(CAST(Pronostico AS float)) AS F
    FROM #Pred GROUP BY Metodo, PeriodoObjetivoKey, AsignaturaKey
  ), N3 AS (
    SELECT 'TOTAL_PERIODO' AS Nivel, Metodo, SUM(CAST(Real AS float)) AS R, SUM(CAST(Pronostico AS float)) AS F
    FROM #Pred GROUP BY Metodo, PeriodoObjetivoKey
  ), Todo AS (SELECT * FROM N1 UNION ALL SELECT * FROM N2 UNION ALL SELECT * FROM N3)
  SELECT Nivel, Metodo, COUNT(*) AS Observaciones,
         CAST(SUM(R) AS int) AS Real, CAST(SUM(F) AS decimal(18,1)) AS Pronosticado,
         CAST(AVG(ABS(R - F)) AS decimal(18,3)) AS MAE,
         CAST(SQRT(AVG(SQUARE(R - F))) AS decimal(18,3)) AS RMSE,
         CAST(100.0 * SUM(ABS(R - F)) / NULLIF(SUM(R), 0) AS decimal(9,2)) AS WAPE_Pct,
         CAST(100.0 * (SUM(F) - SUM(R)) / NULLIF(SUM(R), 0) AS decimal(9,2)) AS Sesgo_Pct
  FROM Todo GROUP BY Nivel, Metodo
  ORDER BY CASE Nivel WHEN 'CARRERA_ASIGNATURA' THEN 1 WHEN 'ASIGNATURA' THEN 2 ELSE 3 END, MAE;

  PRINT '320.C - Métricas por período (nivel asignatura)';
  ;WITH A AS (
    SELECT Metodo, PeriodoObjetivoKey, SUM(CAST(Real AS float)) AS R, SUM(CAST(Pronostico AS float)) AS F
    FROM #Pred GROUP BY Metodo, PeriodoObjetivoKey, AsignaturaKey
  )
  SELECT a.PeriodoObjetivoKey, p.PERIODO_REL, a.Metodo, COUNT(*) AS Asignaturas,
         CAST(AVG(ABS(R - F)) AS decimal(18,3)) AS MAE,
         CAST(100.0 * SUM(ABS(R - F)) / NULLIF(SUM(R), 0) AS decimal(9,2)) AS WAPE_Pct,
         CAST(100.0 * (SUM(F) - SUM(R)) / NULLIF(SUM(R), 0) AS decimal(9,2)) AS Sesgo_Pct
  FROM A a JOIN dw.DimPeriodo p ON p.PeriodoKey = a.PeriodoObjetivoKey
  GROUP BY a.PeriodoObjetivoKey, p.PERIODO_REL, a.Metodo
  ORDER BY a.PeriodoObjetivoKey, MAE;
END;
GO
