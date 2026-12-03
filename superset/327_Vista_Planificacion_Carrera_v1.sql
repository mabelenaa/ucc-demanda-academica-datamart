/* =====================================================================
   327_Vista_Planificacion_Carrera_v1.sql   (versión 327.v1, 01/12/2026)
   Decisión D-13: la demanda proyectada, los cupos y los grupos se
   calculan por ASIGNATURA (unidad de apertura; los grupos pueden ser
   compartidos entre carreras). La carrera se usa como filtro de consulta.

   Crea la vista bi.vw327_PlanificacionCarrera para Apache Superset.
   Grano: escenario × período × asignatura × carrera.
   - Medidas por carrera (ADITIVAS entre carreras y asignaturas):
       DemandaPotencialCarrera   relaciones estudiante–asignatura de la carrera
       CuposAsignadosCarrera     estudiantes conocidos de la carrera con cupo
   - Medidas de la asignatura (NO ADITIVAS entre carreras; se repiten en
     cada fila de carrera de la misma asignatura). En Superset agregarlas
     con MAX por asignatura, nunca con SUM entre carreras:
       DemandaProyectadaAsignatura, CuposPlanificadosAsignatura,
       GruposPlanificadosAsignatura, CuposReservaAsignatura
   - CarrerasConDemanda / AsignaturaCompartida: cuántas carreras aportan
     demanda potencial a la asignatura.
   Las asignaturas planificadas sin demanda potencial (solo reserva)
   aparecen con Carrera = 'SIN DEMANDA POTENCIAL', para que los totales
   concilien con bi.vw322_PlanificacionDosCapas.

   Solo crea una vista nueva. No modifica tablas. REGISTRO no se usa.
   Reversión: DROP VIEW bi.vw327_PlanificacionCarrera;
   SQL Server 2016 (nivel 130).
   ===================================================================== */
USE DM_DemandaAcademica;
GO
IF OBJECT_ID('bi.vw327_PlanificacionCarrera','V') IS NULL
  EXEC('CREATE VIEW bi.vw327_PlanificacionCarrera AS SELECT 1 AS x;');
GO
ALTER VIEW bi.vw327_PlanificacionCarrera
AS
WITH PotCarrera AS (
  SELECT d.Escenario, d.PeriodoKey, d.AsignaturaKey, d.CarreraKey,
         SUM(CONVERT(int, d.DemandaVerificable)) AS DemandaPotencialCarrera
  FROM dw.DemandaPotencialV2 d
  GROUP BY d.Escenario, d.PeriodoKey, d.AsignaturaKey, d.CarreraKey
  HAVING SUM(CONVERT(int, d.DemandaVerificable)) > 0
), AsigCarrera AS (
  SELECT x.Escenario, x.PeriodoKey, x.AsignaturaKey, x.CarreraKey, COUNT(*) AS CuposAsignadosCarrera
  FROM dw.AsignacionDemandaV2 x
  WHERE x.EstadoOferta = 'ASIGNADO'
  GROUP BY x.Escenario, x.PeriodoKey, x.AsignaturaKey, x.CarreraKey
), NCarreras AS (
  SELECT Escenario, PeriodoKey, AsignaturaKey, COUNT(*) AS CarrerasConDemanda
  FROM PotCarrera GROUP BY Escenario, PeriodoKey, AsignaturaKey
)
SELECT p.Escenario,
       p.PeriodoKey,
       dp.PERIODO_REL                                   AS CodigoPeriodo,
       p.Metodo,
       a.CLASE_REL                                      AS CodigoAsignatura,
       a.NombreAsignatura,
       pc.CarreraKey,
       ISNULL(c.CARRERAS_REL, N'SIN DEMANDA POTENCIAL') AS CodigoCarrera,
       ISNULL(c.NombreCarrera, ISNULL(c.CARRERAS_REL, N'SIN DEMANDA POTENCIAL')) AS Carrera,
       ISNULL(pc.DemandaPotencialCarrera, 0)            AS DemandaPotencialCarrera,
       ISNULL(ac.CuposAsignadosCarrera, 0)              AS CuposAsignadosCarrera,
       ISNULL(n.CarrerasConDemanda, 0)                  AS CarrerasConDemanda,
       CASE WHEN ISNULL(n.CarrerasConDemanda, 0) > 1 THEN N'Compartida' ELSE N'Una carrera' END AS AsignaturaCompartida,
       p.DemandaProyectada                              AS DemandaProyectadaAsignatura,
       p.CuposPlanificados                              AS CuposPlanificadosAsignatura,
       p.GruposPlanificados                             AS GruposPlanificadosAsignatura,
       p.CuposReserva                                   AS CuposReservaAsignatura,
       p.FechaCalculo
FROM dw.PlanificacionDosCapas322 p
JOIN dw.DimAsignatura a ON a.AsignaturaKey = p.AsignaturaKey
JOIN dw.DimPeriodo dp   ON dp.PeriodoKey   = p.PeriodoKey
LEFT JOIN PotCarrera pc ON pc.Escenario = p.Escenario AND pc.PeriodoKey = p.PeriodoKey
                       AND pc.AsignaturaKey = p.AsignaturaKey
LEFT JOIN dw.DimCarrera c ON c.CarreraKey = pc.CarreraKey
LEFT JOIN AsigCarrera ac ON ac.Escenario = p.Escenario AND ac.PeriodoKey = p.PeriodoKey
                        AND ac.AsignaturaKey = p.AsignaturaKey AND ac.CarreraKey = pc.CarreraKey
LEFT JOIN NCarreras n   ON n.Escenario = p.Escenario AND n.PeriodoKey = p.PeriodoKey
                       AND n.AsignaturaKey = p.AsignaturaKey;
GO

/* ============================ PRUEBAS ================================ */
/* 327.A Conciliación con bi.vw322 (debe dar diferencias = 0 en todo) */
PRINT '327.A - Conciliación de totales con la planificación por asignatura';
;WITH V327 AS (
  SELECT Escenario, PeriodoKey,
         SUM(DemandaPotencialCarrera) AS Potencial,
         SUM(CuposAsignadosCarrera)   AS Asignados,
         COUNT(DISTINCT CodigoAsignatura) AS Asignaturas
  FROM bi.vw327_PlanificacionCarrera GROUP BY Escenario, PeriodoKey
), V322 AS (
  SELECT Escenario, PeriodoKey,
         SUM(DemandaPotencial) AS Potencial, SUM(CuposAsignadosConocidos) AS Asignados,
         COUNT(*) AS Asignaturas
  FROM bi.vw322_PlanificacionDosCapas GROUP BY Escenario, PeriodoKey
)
SELECT b.Escenario, b.PeriodoKey,
       b.Potencial, v.Potencial - b.Potencial   AS DifPotencial,
       b.Asignados, v.Asignados - b.Asignados   AS DifAsignados,
       b.Asignaturas, v.Asignaturas - b.Asignaturas AS DifAsignaturas
FROM V322 b LEFT JOIN V327 v ON v.Escenario = b.Escenario AND v.PeriodoKey = b.PeriodoKey
ORDER BY b.Escenario, b.PeriodoKey;

/* 327.B Grupos del plan 2026-IIIC: total por asignatura (correcto) frente a
         suma ingenua por carrera (duplica los compartidos) */
PRINT '327.B - Grupos PLAN_FINAL 48: conteo correcto frente a suma por filas de carrera';
SELECT SUM(G) AS GruposCorrecto_MaxPorAsignatura,
       (SELECT SUM(GruposPlanificadosAsignatura) FROM bi.vw327_PlanificacionCarrera
        WHERE Escenario = 'PLAN_FINAL' AND PeriodoKey = 48) AS GruposSiSeSumaPorCarrera,
       SUM(CASE WHEN N > 1 THEN 1 ELSE 0 END) AS AsignaturasCompartidas
FROM (SELECT CodigoAsignatura, MAX(GruposPlanificadosAsignatura) AS G, MAX(CarrerasConDemanda) AS N
      FROM bi.vw327_PlanificacionCarrera
      WHERE Escenario = 'PLAN_FINAL' AND PeriodoKey = 48
      GROUP BY CodigoAsignatura) t;

/* 327.C Ejemplo de consulta por carrera (Ingeniería Industrial, 09) */
PRINT '327.C - Plan 2026-IIIC para una carrera';
SELECT CodigoAsignatura, NombreAsignatura, DemandaPotencialCarrera, CuposAsignadosCarrera,
       AsignaturaCompartida, CarrerasConDemanda,
       GruposPlanificadosAsignatura, CuposPlanificadosAsignatura, CuposReservaAsignatura
FROM bi.vw327_PlanificacionCarrera
WHERE Escenario = 'PLAN_FINAL' AND PeriodoKey = 48 AND CodigoCarrera = N'09'
ORDER BY DemandaPotencialCarrera DESC;
GO
