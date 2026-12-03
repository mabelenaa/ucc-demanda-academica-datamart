/* =====================================================================
   325_Evaluacion_Proyectada_Multianual_v1.sql   (versión 325.v1, 25/11/2026)
   ¿Mejora la demanda proyectada si usa más años de historia?
   Evaluación fuera de muestra (horizonte 1) en hasta 15 cuatrimestres.

   MÉTODOS (solo información anterior a T)
     Volumen:  TotProj(T) = Total(T−3) × [Total(T−1) / Total(T−4)]
               (idéntico en todas las variantes: mismo sesgo total)
     Mezcla:   participación de cada asignatura en el mismo cuatrimestre
               de los k años anteriores: share_a(T−3j) = y_a(T−3j)/Total(T−3j)
     PROY_kA   F_a = TotProj × promedio_{j=1..k} share_a(T−3j),  k = 1, 2, 3
               (PROY_1A equivale a SNAIVE_TENDENCIA)
     HIB_kA    Híbrido por brecha con PROY_kA y la potencial HIST_FINAL
               (solo períodos con potencial: 2024-IC a 2026-IIC)
   EQUIVALENCIAS: asignaturas con el mismo nombre normalizado forman un
   grupo; la historia del grupo se asigna al código con mayor potencial
   en T, o, si no hay potencial, al de aparición más reciente antes de T.
   REAL: dw.MatriculaHistorica189. Solo lectura; no crea objetos.
   ===================================================================== */
USE DM_DemandaAcademica;
SET NOCOUNT ON;
DECLARE @Periodos int = 15, @MinGrupo int = 3, @MaxGrupo int = 30;

/* Calendario e historia */
SELECT v.PeriodoObjetivoKey AS PeriodoKey, 3 * YEAR(v.FechaInicioObjetivo) + v.Ciclo AS Indice
INTO #Cal
FROM dw.vwCalendarioDiurnoV2 v
WHERE v.FechaInicioObjetivo IS NOT NULL
  AND EXISTS (SELECT 1 FROM dw.MatriculaHistorica189 m WHERE m.PeriodoKey = v.PeriodoObjetivoKey);
IF EXISTS (SELECT 1 FROM #Cal GROUP BY Indice HAVING COUNT(*) > 1)
  THROW 63501, 'Dos períodos comparten la misma posición del calendario.', 1;

SELECT c.Indice, m.AsignaturaKey, COUNT(*) AS n
INTO #Obs
FROM dw.MatriculaHistorica189 m
JOIN #Cal c ON c.PeriodoKey = m.PeriodoKey
JOIN dw.DimCarrera k ON k.CarreraKey = m.CarreraKey
WHERE m.CarreraKey IS NOT NULL
GROUP BY c.Indice, m.AsignaturaKey;
SELECT Indice, SUM(n) AS Tot INTO #Tot FROM #Obs GROUP BY Indice;

/* Períodos objetivo: requieren T-1, T-3, T-4, T-6 y T-9 con datos */
SELECT TOP (@Periodos) c.Indice AS T, c.PeriodoKey
INTO #Tg
FROM #Cal c
WHERE EXISTS (SELECT 1 FROM #Tot x WHERE x.Indice = c.Indice)
  AND (SELECT COUNT(*) FROM #Tot x
       WHERE x.Indice IN (c.Indice - 1, c.Indice - 3, c.Indice - 4, c.Indice - 6, c.Indice - 9)) = 5
ORDER BY c.Indice DESC;

/* Grupos de equivalencia por nombre normalizado */
;WITH N AS (
  SELECT AsignaturaKey,
         UPPER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(ISNULL(NombreAsignatura, ''), '  ', ' '), '  ', ' '), '  ', ' '))))
           COLLATE Latin1_General_CI_AI AS Nombre
  FROM dw.DimAsignatura
)
SELECT AsignaturaKey,
       CASE WHEN Nombre = '' THEN AsignaturaKey ELSE MIN(AsignaturaKey) OVER (PARTITION BY Nombre) END AS Grupo
INTO #G FROM N;

/* Potencial (ex ante) y última aparición antes de T */
SELECT t.T, d.AsignaturaKey, SUM(CONVERT(int, d.DemandaVerificable)) AS POT
INTO #Pot
FROM #Tg t JOIN dw.DemandaPotencialV2 d ON d.PeriodoKey = t.PeriodoKey AND d.Escenario = 'HIST_FINAL'
GROUP BY t.T, d.AsignaturaKey;
SELECT t.T, o.AsignaturaKey, MAX(o.Indice) AS Ult
INTO #Ult FROM #Tg t JOIN #Obs o ON o.Indice < t.T GROUP BY t.T, o.AsignaturaKey;

/* Código representante de cada grupo en T */
;WITH Cand AS (
  SELECT u.T, g.Grupo, u.AsignaturaKey, u.Ult, ISNULL(p.POT, 0) AS POT
  FROM #Ult u JOIN #G g ON g.AsignaturaKey = u.AsignaturaKey
  LEFT JOIN #Pot p ON p.T = u.T AND p.AsignaturaKey = u.AsignaturaKey
  UNION
  SELECT p.T, g.Grupo, p.AsignaturaKey, u.Ult, p.POT
  FROM #Pot p JOIN #G g ON g.AsignaturaKey = p.AsignaturaKey
  LEFT JOIN #Ult u ON u.T = p.T AND u.AsignaturaKey = p.AsignaturaKey
), R AS (
  SELECT *, ROW_NUMBER() OVER (PARTITION BY T, Grupo ORDER BY POT DESC, ISNULL(Ult, -1) DESC, AsignaturaKey) AS rn
  FROM Cand
)
SELECT T, Grupo, AsignaturaKey AS Rep INTO #Rep FROM R WHERE rn = 1;

/* Participación del mismo cuatrimestre de los años 1, 2 y 3 anteriores */
SELECT t.T, r.Rep AS AsignaturaKey, l.k, SUM(o.n) * 1.0 / MAX(tt.Tot) AS Share
INTO #Sh
FROM #Tg t
CROSS JOIN (VALUES (1), (2), (3)) l(k)
JOIN #Obs o ON o.Indice = t.T - 3 * l.k
JOIN #Tot tt ON tt.Indice = t.T - 3 * l.k
JOIN #G g ON g.AsignaturaKey = o.AsignaturaKey
JOIN #Rep r ON r.T = t.T AND r.Grupo = g.Grupo
GROUP BY t.T, r.Rep, l.k;

SELECT t.T, t.PeriodoKey, t3.Tot * (t1.Tot * 1.0 / NULLIF(t4.Tot, 0)) AS TotProj
INTO #TP
FROM #Tg t
JOIN #Tot t1 ON t1.Indice = t.T - 1
JOIN #Tot t3 ON t3.Indice = t.T - 3
JOIN #Tot t4 ON t4.Indice = t.T - 4;

SELECT s.T, s.AsignaturaKey,
       tp.TotProj * SUM(CASE WHEN s.k = 1 THEN s.Share ELSE 0 END) AS F1,
       tp.TotProj * SUM(CASE WHEN s.k <= 2 THEN s.Share ELSE 0 END) / 2.0 AS F2,
       tp.TotProj * SUM(s.Share) / 3.0 AS F3
INTO #Fc
FROM #Sh s JOIN #TP tp ON tp.T = s.T
GROUP BY s.T, s.AsignaturaKey, tp.TotProj;

/* Universo y base de evaluación */
SELECT t.T, t.PeriodoKey, x.AsignaturaKey
INTO #U
FROM #Tg t
CROSS APPLY (SELECT AsignaturaKey FROM #Fc WHERE T = t.T
             UNION SELECT AsignaturaKey FROM #Obs WHERE Indice = t.T
             UNION SELECT AsignaturaKey FROM #Pot WHERE T = t.T AND POT > 0) x;

SELECT u.T, u.PeriodoKey, u.AsignaturaKey, ISNULL(o.n, 0) * 1.0 AS R,
       ISNULL(f.F1, 0) AS F1, ISNULL(f.F2, 0) AS F2, ISNULL(f.F3, 0) AS F3, p.POT
INTO #B
FROM #U u
LEFT JOIN #Obs o ON o.Indice = u.T AND o.AsignaturaKey = u.AsignaturaKey
LEFT JOIN #Fc f ON f.T = u.T AND f.AsignaturaKey = u.AsignaturaKey
LEFT JOIN #Pot p ON p.T = u.T AND p.AsignaturaKey = u.AsignaturaKey;

SELECT T, SUM(ISNULL(POT, 0)) AS TPOT, SUM(F1) AS S1, SUM(F2) AS S2, SUM(F3) AS S3,
       MAX(CASE WHEN POT IS NOT NULL THEN 1 ELSE 0 END) AS TienePot
INTO #S FROM #B GROUP BY T;

SELECT b.T, b.PeriodoKey, b.AsignaturaKey, b.R, s.TienePot, v.Metodo, v.F,
       CASE WHEN ROUND(b.R, 0) < @MinGrupo THEN 0 ELSE CEILING(ROUND(b.R, 0) / @MaxGrupo) END AS GR,
       CASE WHEN ROUND(v.F, 0) < @MinGrupo THEN 0 ELSE CEILING(ROUND(v.F, 0) / @MaxGrupo) END AS GF
INTO #E
FROM #B b JOIN #S s ON s.T = b.T
CROSS APPLY (VALUES
  ('PROY_1A', b.F1), ('PROY_2A', b.F2), ('PROY_3A', b.F3),
  ('HIB_1A', CASE WHEN s.TienePot = 1 THEN ISNULL(b.POT, 0)
                + CASE WHEN s.S1 > s.TPOT AND s.S1 > 0 THEN (s.S1 - s.TPOT) * b.F1 / s.S1 ELSE 0 END END),
  ('HIB_2A', CASE WHEN s.TienePot = 1 THEN ISNULL(b.POT, 0)
                + CASE WHEN s.S2 > s.TPOT AND s.S2 > 0 THEN (s.S2 - s.TPOT) * b.F2 / s.S2 ELSE 0 END END),
  ('HIB_3A', CASE WHEN s.TienePot = 1 THEN ISNULL(b.POT, 0)
                + CASE WHEN s.S3 > s.TPOT AND s.S3 > 0 THEN (s.S3 - s.TPOT) * b.F3 / s.S3 ELSE 0 END END)
) v(Metodo, F)
WHERE v.F IS NOT NULL;

PRINT '325.A - Períodos evaluados';
SELECT t.PeriodoKey, p.PERIODO_REL, t.T AS Indice, CAST(tt.Tot AS int) AS InscripcionesReales,
       CAST(tp.TotProj AS decimal(18,1)) AS VolumenProyectado, s.TienePot AS ConPotencial
FROM #Tg t JOIN dw.DimPeriodo p ON p.PeriodoKey = t.PeriodoKey
JOIN #Tot tt ON tt.Indice = t.T JOIN #TP tp ON tp.T = t.T JOIN #S s ON s.T = t.T
ORDER BY t.T;

PRINT '325.B - Agregado por método (TODOS = todos los períodos; DESDE_2024 = períodos con potencial)';
;WITH X AS (
  SELECT 'TODOS' AS Ventana, * FROM #E
  UNION ALL SELECT 'DESDE_2024', * FROM #E WHERE TienePot = 1
)
SELECT Ventana, Metodo, COUNT(DISTINCT T) AS Periodos,
       CAST(SUM(R) AS int) AS Real, CAST(SUM(F) AS decimal(18,1)) AS Pronosticado,
       CAST(AVG(ABS(R - F)) AS decimal(18,3)) AS MAE,
       CAST(100.0 * SUM(ABS(R - F)) / NULLIF(SUM(R), 0) AS decimal(9,2)) AS WAPE_Pct,
       CAST(100.0 * (SUM(F) - SUM(R)) / NULLIF(SUM(R), 0) AS decimal(9,2)) AS Sesgo_Pct,
       SUM(ABS(GF - GR)) AS ErrorGruposAbs, SUM(GR) AS GruposSegunReal, SUM(GF) AS GruposPronosticados
FROM X
GROUP BY Ventana, Metodo
ORDER BY Ventana DESC, Metodo;

PRINT '325.C - WAPE por período y método';
SELECT e.PeriodoKey, p.PERIODO_REL, e.Metodo,
       CAST(100.0 * SUM(ABS(e.R - e.F)) / NULLIF(SUM(e.R), 0) AS decimal(9,2)) AS WAPE_Pct,
       SUM(ABS(e.GF - e.GR)) AS ErrorGruposAbs
FROM #E e JOIN dw.DimPeriodo p ON p.PeriodoKey = e.PeriodoKey
GROUP BY e.PeriodoKey, p.PERIODO_REL, e.T, e.Metodo
ORDER BY e.T, e.Metodo;
