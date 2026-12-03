/* =====================================================================
   120_Matricula_Historica.sql   (versión 120.v1, 03/12/2026; origen: 189)
   Procedimiento etl.usp189_CargarMatriculaHistorica: consolida las
   inscripciones del turno diurno (REG_260A histórico y REG_270A actual)
   por período, estudiante y asignatura en dw.MatriculaHistorica189.
   Excluye posgrado y períodos especiales; usa solo períodos terminados
   antes de la fecha de la copia de SIAGES (actualizar al renovarla).
   SIAGES solo se lee. Requisito: database/100_Estructura_Base.sql.
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
USE DM_DemandaAcademica;
GO
IF OBJECT_ID('etl.usp189_CargarMatriculaHistorica','P') IS NULL
  EXEC('CREATE PROCEDURE etl.usp189_CargarMatriculaHistorica AS RETURN 0;');
GO
ALTER PROCEDURE [etl].[usp189_CargarMatriculaHistorica]
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 /* Periodos ordinarios, excluye posgrado y periodos especiales.
    FechaFin anterior a cada corte: evita fuga temporal de entrenamiento. */
 IF OBJECT_ID('tempdb..#periodos') IS NOT NULL DROP TABLE #periodos;
 SELECT p.PeriodoKey, LTRIM(RTRIM(p.PERIODO_REL)) AS PeriodoCodigo,
        p.FechaInicio,p.FechaFin
 INTO #periodos
 FROM dw.DimPeriodo p
 WHERE p.PeriodoKey BETWEEN 1 AND 48
   AND p.FechaInicio IS NOT NULL AND p.FechaFin IS NOT NULL
   AND p.FechaInicio < p.FechaFin
   AND p.FechaFin < '2026-09-21'
   AND UPPER(LTRIM(RTRIM(p.PERIODO_REL))) LIKE '%DIURNO'
   AND UPPER(LTRIM(RTRIM(p.PERIODO_REL))) NOT LIKE '%PG%';
 CREATE UNIQUE CLUSTERED INDEX IX_189_P ON #periodos(PeriodoKey);
 IF OBJECT_ID('tempdb..#fuentes') IS NOT NULL DROP TABLE #fuentes;
 SELECT p.PeriodoKey,
        LTRIM(RTRIM(h.ID_REL)) AS EstudianteId,
        a.AsignaturaKey, c.CarreraKey,
        CAST(1 AS tinyint) AS Prioridad, CAST('REG_260A' AS varchar(12)) AS Fuente
 INTO #fuentes
 FROM REGISTRO.dbo.REG_260A h
 JOIN #periodos p ON p.PeriodoCodigo=LTRIM(RTRIM(h.PERIODO_REL))
 JOIN dw.DimAsignatura a ON LTRIM(RTRIM(a.CLASE_REL))=LTRIM(RTRIM(h.CLASE_REL))
 LEFT JOIN dw.DimCarrera c ON LTRIM(RTRIM(c.CARRERAS_REL))=LTRIM(RTRIM(h.CARRERAS_REL))
 WHERE h.ID_REL IS NOT NULL AND LTRIM(RTRIM(h.ID_REL))<>''
   AND h.CLASE_REL IS NOT NULL AND LTRIM(RTRIM(h.CLASE_REL))<>''
   AND LTRIM(RTRIM(h.SUCURSAL_REL))='01'
 UNION ALL
 SELECT p.PeriodoKey,
        LTRIM(RTRIM(i.ID_REL)),a.AsignaturaKey,c.CarreraKey,
        CAST(2 AS tinyint),CAST('REG_270A' AS varchar(12))
 FROM REGISTRO.dbo.REG_270A i
 JOIN #periodos p ON p.PeriodoCodigo=LTRIM(RTRIM(i.PERIODO_REL))
 JOIN dw.DimAsignatura a ON LTRIM(RTRIM(a.CLASE_REL))=LTRIM(RTRIM(i.CLASE_REL))
 LEFT JOIN dw.DimCarrera c ON LTRIM(RTRIM(c.CARRERAS_REL))=LTRIM(RTRIM(i.CARRERAS_REL))
 JOIN REGISTRO.dbo.REG_010A e ON LTRIM(RTRIM(e.ID_REL))=LTRIM(RTRIM(i.ID_REL))
 WHERE i.ID_REL IS NOT NULL AND LTRIM(RTRIM(i.ID_REL))<>''
   AND i.CLASE_REL IS NOT NULL AND LTRIM(RTRIM(i.CLASE_REL))<>''
   AND LTRIM(RTRIM(e.SUCURSAL_REL))='01';
 CREATE NONCLUSTERED INDEX IX_189_F ON #fuentes(PeriodoKey,EstudianteId,AsignaturaKey,Prioridad);
 IF OBJECT_ID('tempdb..#dedup') IS NOT NULL DROP TABLE #dedup;
 ;WITH x AS (
  SELECT f.*,
   ROW_NUMBER() OVER(PARTITION BY PeriodoKey,EstudianteId,AsignaturaKey
       ORDER BY Prioridad,CASE WHEN CarreraKey IS NULL THEN 1 ELSE 0 END,CarreraKey) AS rn,
   MAX(CASE WHEN Prioridad=1 THEN 1 ELSE 0 END) OVER
       (PARTITION BY PeriodoKey,EstudianteId,AsignaturaKey) AS Hist,
   MAX(CASE WHEN Prioridad=2 THEN 1 ELSE 0 END) OVER
       (PARTITION BY PeriodoKey,EstudianteId,AsignaturaKey) AS Actual
  FROM #fuentes f
 )
 SELECT PeriodoKey,EstudianteId,AsignaturaKey,CarreraKey,Fuente,
        CAST(Hist AS bit) AS Hist,CAST(Actual AS bit) AS Actual
 INTO #dedup FROM x WHERE rn=1;
 BEGIN TRAN;
 DELETE FROM dw.MatriculaHistorica189;
 INSERT INTO dw.MatriculaHistorica189
 (PeriodoKey,EstudianteId,AsignaturaKey,CarreraKey,FuentePrincipal,TieneHistorico,TieneInscripcionActual)
 SELECT PeriodoKey,EstudianteId,AsignaturaKey,CarreraKey,Fuente,Hist,Actual FROM #dedup;
 COMMIT;
 PRINT '189.A - Cobertura historica y fuentes por periodo';
 SELECT p.PeriodoKey,p.PeriodoCodigo AS PERIODO_REL,p.FechaInicio,p.FechaFin,
        COUNT(m.EstudianteId) AS InscripcionesUnicas,
        COUNT(DISTINCT m.EstudianteId) AS EstudiantesUnicos,
        COUNT(DISTINCT m.AsignaturaKey) AS Asignaturas,
        SUM(CASE WHEN m.TieneHistorico=1 AND m.TieneInscripcionActual=1 THEN 1 ELSE 0 END) AS CoincidenEnAmbasFuentes,
        SUM(CASE WHEN m.FuentePrincipal='REG_270A' THEN 1 ELSE 0 END) AS SoloFuenteActual
 FROM #periodos p LEFT JOIN dw.MatriculaHistorica189 m ON m.PeriodoKey=p.PeriodoKey
 GROUP BY p.PeriodoKey,p.PeriodoCodigo,p.FechaInicio,p.FechaFin
 ORDER BY p.FechaInicio;
 PRINT '189.B - Calidad de origen';
 SELECT COUNT_BIG(*) AS FilasFuente,COUNT(DISTINCT EstudianteId) AS EstudiantesFuente,
        SUM(CASE WHEN CarreraKey IS NULL THEN 1 ELSE 0 END) AS FilasSinCarreraMapeada
 FROM #fuentes;
 PRINT '189.C - Filas finales y duplicados';
 SELECT COUNT_BIG(*) AS MatriculasUnicas,
        SUM(CASE WHEN CarreraKey IS NULL THEN 1 ELSE 0 END) AS SinCarreraMapeada,
        SUM(CASE WHEN TieneHistorico=1 AND TieneInscripcionActual=1 THEN 1 ELSE 0 END) AS EnAmbasFuentes
 FROM dw.MatriculaHistorica189;
 PRINT '189.D - Disponibilidad antes de los cortes de entrenamiento';
 SELECT t.PeriodoKey AS PeriodoObjetivo,t.FechaCorte,
        COUNT(DISTINCT p.PeriodoKey) AS PeriodosHistoricosDisponibles,
        COUNT_BIG(m.EstudianteId) AS InscripcionesHistoricas
 FROM (SELECT 47 AS PeriodoKey,CONVERT(date,'20260531') AS FechaCorte
       UNION ALL SELECT 48,CONVERT(date,'20260920')) t
 LEFT JOIN #periodos p ON p.FechaFin<t.FechaCorte
 LEFT JOIN dw.MatriculaHistorica189 m ON m.PeriodoKey=p.PeriodoKey
 GROUP BY t.PeriodoKey,t.FechaCorte ORDER BY t.PeriodoKey;
END;
GO
