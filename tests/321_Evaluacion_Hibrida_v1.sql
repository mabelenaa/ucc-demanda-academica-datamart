/* =====================================================================
   321_Evaluacion_Hibrida.sql   (versión 321.v1, 24/11/2026)
   Evaluación fuera de muestra, por ASIGNATURA (unidad de apertura de
   grupos), de la demanda proyectada y de pronósticos híbridos que
   combinan la demanda potencial (mezcla de asignaturas) con la demanda
   proyectada (volumen total). Las demandas potencial y proyectada se
   conservan separadas; el híbrido es una tercera medida para planificar.

   MÉTODOS (período T; solo información disponible antes de T)
   SNAIVE_TENDENCIA  Proyectada de referencia (320, escenario REF_GLOBAL)
   POTENCIAL         Demanda potencial verificable (310.v5, HIST_FINAL)
   HIBRIDO_PROP      POT_a × (ΣSNT / ΣPOT): expande la potencial al
                     volumen proyectado, en proporción a su mezcla
   HIBRIDO_BRECHA    POT_a + max(ΣSNT − ΣPOT, 0) × SNT_a / ΣSNT: añade la
                     demanda no observada repartida según la historia
   MAXIMO            max(POT_a, SNT_a)
   REAL: dw.MatriculaHistorica189 (CarreraKey no nula).
   UNIVERSO: asignaturas con valor > 0 en el real o en algún método.

   MÉTRICAS: MAE, RMSE, WAPE, sesgo; y planificación de grupos:
   G(x) = 0 si round(x) < 3; si no, ceiling(round(x)/30) (mismos
   límites que usp311). Se informa error absoluto de grupos y el % de
   asignaturas con el número exacto de grupos.

   Requisitos: 320 (REF_GLOBAL) y 343 (HIST_FINAL) ejecutados.
   Solo lectura: no crea ni modifica objetos.
   ===================================================================== */
USE DM_DemandaAcademica;
SET NOCOUNT ON;

DECLARE @MinGrupo int = 3, @MaxGrupo int = 30;

PRINT '321.0 - Modelo de transiciones archivado (229), solo si existe en el servidor';
IF OBJECT_ID('dw.ProyeccionTransiciones229','U') IS NOT NULL
  EXEC('SELECT PeriodoObjetivoKey, FechaCorte, VersionModelo, COUNT(*) AS Pares
        FROM dw.ProyeccionTransiciones229 GROUP BY PeriodoObjetivoKey, FechaCorte, VersionModelo');

/* Base por período y asignatura */
;WITH Per AS (
  SELECT DISTINCT d.PeriodoKey
  FROM dw.DemandaPotencialV2 d
  WHERE d.Escenario = 'HIST_FINAL'
    AND EXISTS (SELECT 1 FROM dw.EvaluacionPronostico320 e
                WHERE e.Escenario = 'REF_GLOBAL' AND e.PeriodoObjetivoKey = d.PeriodoKey)
), Pot AS (
  SELECT d.PeriodoKey, d.AsignaturaKey, CAST(SUM(CONVERT(int, d.DemandaVerificable)) AS float) AS POT
  FROM dw.DemandaPotencialV2 d JOIN Per p ON p.PeriodoKey = d.PeriodoKey
  WHERE d.Escenario = 'HIST_FINAL'
  GROUP BY d.PeriodoKey, d.AsignaturaKey
), Snt AS (
  SELECT e.PeriodoObjetivoKey AS PeriodoKey, e.AsignaturaKey, SUM(CAST(e.Pronostico AS float)) AS SNT
  FROM dw.EvaluacionPronostico320 e JOIN Per p ON p.PeriodoKey = e.PeriodoObjetivoKey
  WHERE e.Escenario = 'REF_GLOBAL' AND e.Metodo = 'SNAIVE_TENDENCIA'
  GROUP BY e.PeriodoObjetivoKey, e.AsignaturaKey
), Rea AS (
  SELECT m.PeriodoKey, m.AsignaturaKey, CAST(COUNT(*) AS float) AS R
  FROM dw.MatriculaHistorica189 m JOIN Per p ON p.PeriodoKey = m.PeriodoKey
  WHERE m.CarreraKey IS NOT NULL
  GROUP BY m.PeriodoKey, m.AsignaturaKey
), U AS (
  SELECT PeriodoKey, AsignaturaKey FROM Pot WHERE POT > 0
  UNION SELECT PeriodoKey, AsignaturaKey FROM Snt WHERE SNT > 0
  UNION SELECT PeriodoKey, AsignaturaKey FROM Rea
)
SELECT u.PeriodoKey, u.AsignaturaKey,
       ISNULL(r.R, 0) AS R, ISNULL(p.POT, 0) AS POT, ISNULL(s.SNT, 0) AS SNT
INTO #B
FROM U u
LEFT JOIN Pot p ON p.PeriodoKey = u.PeriodoKey AND p.AsignaturaKey = u.AsignaturaKey
LEFT JOIN Snt s ON s.PeriodoKey = u.PeriodoKey AND s.AsignaturaKey = u.AsignaturaKey
LEFT JOIN Rea r ON r.PeriodoKey = u.PeriodoKey AND r.AsignaturaKey = u.AsignaturaKey;

SELECT PeriodoKey, SUM(POT) AS TPOT, SUM(SNT) AS TSNT INTO #T FROM #B GROUP BY PeriodoKey;

SELECT b.PeriodoKey, b.AsignaturaKey, b.R, v.Metodo, v.F
INTO #F
FROM #B b JOIN #T t ON t.PeriodoKey = b.PeriodoKey
CROSS APPLY (VALUES
  ('SNAIVE_TENDENCIA', b.SNT),
  ('POTENCIAL',        b.POT),
  ('HIBRIDO_PROP',     CASE WHEN t.TPOT > 0 THEN b.POT * t.TSNT / t.TPOT ELSE b.SNT END),
  ('HIBRIDO_BRECHA',   b.POT + CASE WHEN t.TSNT > t.TPOT AND t.TSNT > 0
                                    THEN (t.TSNT - t.TPOT) * b.SNT / t.TSNT ELSE 0 END),
  ('MAXIMO',           CASE WHEN b.POT > b.SNT THEN b.POT ELSE b.SNT END)
) v(Metodo, F);

SELECT f.*, c.Ciclo,
       CASE WHEN ROUND(f.R, 0) < @MinGrupo THEN 0 ELSE CEILING(ROUND(f.R, 0) / @MaxGrupo) END AS GR,
       CASE WHEN ROUND(f.F, 0) < @MinGrupo THEN 0 ELSE CEILING(ROUND(f.F, 0) / @MaxGrupo) END AS GF
INTO #E
FROM #F f JOIN dw.vwCalendarioDiurnoV2 c ON c.PeriodoObjetivoKey = f.PeriodoKey;

PRINT '321.A - Métricas por asignatura (todos los períodos evaluados)';
SELECT Metodo, COUNT(*) AS Observaciones, COUNT(DISTINCT PeriodoKey) AS Periodos,
       CAST(SUM(R) AS int) AS Real, CAST(SUM(F) AS decimal(18,1)) AS Pronosticado,
       CAST(AVG(ABS(R - F)) AS decimal(18,3)) AS MAE,
       CAST(SQRT(AVG(SQUARE(R - F))) AS decimal(18,3)) AS RMSE,
       CAST(100.0 * SUM(ABS(R - F)) / NULLIF(SUM(R), 0) AS decimal(9,2)) AS WAPE_Pct,
       CAST(100.0 * (SUM(F) - SUM(R)) / NULLIF(SUM(R), 0) AS decimal(9,2)) AS Sesgo_Pct,
       SUM(ABS(GF - GR)) AS ErrorGruposAbs, SUM(GR) AS GruposReales, SUM(GF) AS GruposPronosticados,
       CAST(100.0 * SUM(CASE WHEN GF = GR THEN 1 ELSE 0 END)
            / NULLIF(SUM(CASE WHEN GF > 0 OR GR > 0 THEN 1 ELSE 0 END), 0) AS decimal(6,2)) AS PctAsignaturasGruposExactos
FROM #E
GROUP BY Metodo
ORDER BY WAPE_Pct;

PRINT '321.B - WAPE por asignatura y sesgo, por ciclo del período (IC / IIC / IIIC)';
SELECT Ciclo, Metodo,
       CAST(100.0 * SUM(ABS(R - F)) / NULLIF(SUM(R), 0) AS decimal(9,2)) AS WAPE_Pct,
       CAST(100.0 * (SUM(F) - SUM(R)) / NULLIF(SUM(R), 0) AS decimal(9,2)) AS Sesgo_Pct,
       SUM(ABS(GF - GR)) AS ErrorGruposAbs, SUM(GR) AS GruposReales
FROM #E
GROUP BY Ciclo, Metodo
ORDER BY Ciclo, WAPE_Pct;

PRINT '321.C - Por período (nivel asignatura)';
SELECT e.PeriodoKey, p.PERIODO_REL, e.Metodo,
       CAST(SUM(e.R) AS int) AS Real, CAST(SUM(e.F) AS decimal(18,1)) AS Pronosticado,
       CAST(100.0 * SUM(ABS(e.R - e.F)) / NULLIF(SUM(e.R), 0) AS decimal(9,2)) AS WAPE_Pct,
       CAST(100.0 * (SUM(e.F) - SUM(e.R)) / NULLIF(SUM(e.R), 0) AS decimal(9,2)) AS Sesgo_Pct,
       SUM(ABS(e.GF - e.GR)) AS ErrorGruposAbs, SUM(e.GR) AS GruposReales
FROM #E e JOIN dw.DimPeriodo p ON p.PeriodoKey = e.PeriodoKey
GROUP BY e.PeriodoKey, p.PERIODO_REL, e.Metodo
ORDER BY e.PeriodoKey, WAPE_Pct;

PRINT '321.D - Volumen: potencial, proyectada y real por período (factor de expansión)';
SELECT t.PeriodoKey, CAST(t.TPOT AS int) AS Potencial, CAST(t.TSNT AS decimal(18,1)) AS Proyectada,
       CAST((SELECT SUM(R) FROM #B b WHERE b.PeriodoKey = t.PeriodoKey) AS int) AS Real,
       CAST(t.TSNT / NULLIF(t.TPOT, 0) AS decimal(9,3)) AS FactorExpansion
FROM #T t ORDER BY t.PeriodoKey;
