/* =====================================================================
   323_Evaluacion_Equivalencias_v3.sql   (versión 323.v3, 25/11/2026)
   Historial: v1 sin/con tabla | v2 agrega equivalencia por nombre y 323.0
              v3 corrige 323.0 (error 130: EXISTS dentro de SUM)
   Evaluación fuera de muestra (8 períodos, 37-47) del efecto de las
   equivalencias de asignaturas sobre la proyectada y la planificación.
   Combinaciones: SNAIVE_TENDENCIA y HIBRIDO_BRECHA, con equivalencias
   0 (no), 1 (tabla SIAGES) y 2 (tabla + nombre normalizado).
   Usa usp322 (322_Planificacion_DosCapas_v3.sql) con la potencial HIST_FINAL; escribe en
   dw.PlanificacionDosCapas322 (escenario HIST_FINAL).
   ===================================================================== */
USE DM_DemandaAcademica;
SET NOCOUNT ON;

PRINT '323.0 - Cobertura de la tabla de equivalencias de SIAGES';
;WITH E AS (
  SELECT LTRIM(RTRIM(CLASE_REL_EQAS1)) COLLATE DATABASE_DEFAULT AS A,
         LTRIM(RTRIM(CLASE_REL_EQAS2)) COLLATE DATABASE_DEFAULT AS B
  FROM REGISTRO.dbo.EQUIVALENCIA_ASIGNATURA)
SELECT COUNT(*) AS Pares,
       SUM(CASE WHEN a1.AsignaturaKey IS NOT NULL AND a2.AsignaturaKey IS NOT NULL THEN 1 ELSE 0 END) AS ParesEnDimension,
       SUM(CASE WHEN E.A LIKE '____26%' OR E.B LIKE '____26%' THEN 1 ELSE 0 END) AS ParesConPensum2026
FROM E
OUTER APPLY (SELECT TOP (1) AsignaturaKey FROM dw.DimAsignatura a WHERE a.CLASE_REL = E.A) a1
OUTER APPLY (SELECT TOP (1) AsignaturaKey FROM dw.DimAsignatura a WHERE a.CLASE_REL = E.B) a2;

CREATE TABLE #Res(PeriodoKey int, Metodo varchar(30), Equivalencias tinyint,
                  Real float, Pron float, AbsErr float, GR int, GF int, ErrG int,
                  SinCupo float, Sobrantes float);

DECLARE @P int, @M varchar(30), @E tinyint;
DECLARE cur CURSOR LOCAL FAST_FORWARD FOR
  SELECT p.v, m.v, e.v
  FROM (VALUES (37),(38),(39),(41),(42),(43),(46),(47)) p(v)
  CROSS JOIN (VALUES ('SNAIVE_TENDENCIA'),('HIBRIDO_BRECHA')) m(v)
  CROSS JOIN (VALUES (CAST(0 AS tinyint)),(CAST(1 AS tinyint)),(CAST(2 AS tinyint))) e(v);
OPEN cur; FETCH NEXT FROM cur INTO @P, @M, @E;
WHILE @@FETCH_STATUS = 0
BEGIN
  EXEC etl.usp322_PlanificarDosCapas @Escenario = 'HIST_FINAL', @PeriodoKey = @P, @Metodo = @M,
       @UsarEquivalencias = @E, @MostrarResultados = 0, @Aplicar = 1;
  INSERT #Res
  SELECT @P, @M, @E,
         SUM(r), SUM(f), SUM(ABS(r - f)), SUM(gr), SUM(GruposPlanificados), SUM(ABS(GruposPlanificados - gr)),
         SUM(CASE WHEN r > CuposPlanificados THEN r - CuposPlanificados ELSE 0 END),
         SUM(CASE WHEN CuposPlanificados > r THEN CuposPlanificados - r ELSE 0 END)
  FROM (SELECT CAST(ISNULL(RealObservado, 0) AS float) AS r, CAST(DemandaPlanificar AS float) AS f,
               GruposPlanificados, CuposPlanificados,
               CASE WHEN ISNULL(RealObservado, 0) < 3 THEN 0 ELSE CEILING(ISNULL(RealObservado, 0) / 30.0) END AS gr
        FROM dw.PlanificacionDosCapas322 WHERE Escenario = 'HIST_FINAL' AND PeriodoKey = @P) x;
  FETCH NEXT FROM cur INTO @P, @M, @E;
END;
CLOSE cur; DEALLOCATE cur;

PRINT '323.A - Agregado 8 períodos (nivel asignatura)';
SELECT Metodo, Equivalencias,
       CAST(SUM(Real) AS int) AS Real, CAST(SUM(Pron) AS decimal(18,1)) AS Pronosticado,
       CAST(100.0 * SUM(AbsErr) / NULLIF(SUM(Real), 0) AS decimal(9,2)) AS WAPE_Pct,
       CAST(100.0 * (SUM(Pron) - SUM(Real)) / NULLIF(SUM(Real), 0) AS decimal(9,2)) AS Sesgo_Pct,
       SUM(GR) AS GruposSegunReal, SUM(GF) AS GruposPlanificados, SUM(ErrG) AS ErrorGruposAbs,
       CAST(SUM(SinCupo) AS int) AS EstudiantesSinCupo, CAST(SUM(Sobrantes) AS int) AS CuposSobrantes
FROM #Res GROUP BY Metodo, Equivalencias ORDER BY Metodo, Equivalencias;

PRINT '323.B - Por período';
SELECT PeriodoKey, Metodo, Equivalencias,
       CAST(100.0 * AbsErr / NULLIF(Real, 0) AS decimal(9,2)) AS WAPE_Pct,
       ErrG AS ErrorGruposAbs, GR AS GruposSegunReal,
       CAST(SinCupo AS int) AS EstudiantesSinCupo, CAST(Sobrantes AS int) AS CuposSobrantes
FROM #Res ORDER BY PeriodoKey, Metodo, Equivalencias;


/* 323.R - Restauración de la configuración vigente (D-11) en HIST_FINAL.
   El ciclo anterior reescribe HIST_FINAL con cada combinación; este paso
   deja de nuevo HIBRIDO_BRECHA con @UsarEquivalencias = 2 en los 8 períodos. */
DECLARE @PR int;
DECLARE curR CURSOR LOCAL FAST_FORWARD FOR SELECT v FROM (VALUES (37),(38),(39),(41),(42),(43),(46),(47)) t(v);
OPEN curR; FETCH NEXT FROM curR INTO @PR;
WHILE @@FETCH_STATUS = 0
BEGIN
  EXEC etl.usp322_PlanificarDosCapas @Escenario = 'HIST_FINAL', @PeriodoKey = @PR, @Metodo = 'HIBRIDO_BRECHA',
       @UsarEquivalencias = 2, @MostrarResultados = 0, @Aplicar = 1;
  FETCH NEXT FROM curR INTO @PR;
END;
CLOSE curR; DEALLOCATE curR;
PRINT '323.R - HIST_FINAL restaurado a la configuración vigente';
