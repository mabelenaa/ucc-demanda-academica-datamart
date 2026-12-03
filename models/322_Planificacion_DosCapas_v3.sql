/* =====================================================================
   322_Planificacion_DosCapas_v3.sql   (versión 322.v3, 24/11/2026)
   Historial: v1 dos capas | v2 equivalencias por tabla | v3 equivalencias por nombre
   v2/v3: equivalencias de asignaturas para trasladar la historia del pensum
       anterior al código vigente. @UsarEquivalencias: 0 = no; 1 = tabla
       REGISTRO.dbo.EQUIVALENCIA_ASIGNATURA (solo lectura); 2 = tabla +
       mismo nombre normalizado (mayúsculas, sin acentos, espacios
       simples) en dw.DimAsignatura. Ver doc. 26 y 27.
   Decisión D-10: planificación en dos capas.
     Capa 1 (volumen): cupos y grupos por asignatura dimensionados con la
       demanda para planificar (método seleccionado en 321:
       HIBRIDO_BRECHA = POT_a + max(ΣSNT − ΣPOT, 0) × SNT_a / ΣSNT).
     Capa 2 (asignación): los estudiantes conocidos se asignan con la
       demanda potencial (usp310 + usp311).
     Reserva = cupos planificados − cupos asignados a estudiantes conocidos.
   La demanda potencial y la proyectada se guardan por separado.

   Proyectada (SNAIVE_TENDENCIA, horizonte 1, solo historia anterior a T):
     SNT_a = y_a(T−3) × [Total(T−1) / Total(T−4)], con dw.MatriculaHistorica189.
   Regla de cupos: CuposPlanificados = max(round(DemandaPlanificar), cupos
   asignados a conocidos); Grupos = 0 si cupos < mínimo; si no,
   ceiling(cupos / máximo). Mismos límites que usp311.

   Si el período ya tiene matrícula observada, se informa el error
   (validación); si no, es una planificación del período siguiente.
   EQUIVALENCIAS: la historia y(T−3) de cada asignatura se asigna al
   código de su grupo de equivalencia directa (ida y vuelta) con mayor
   demanda potencial en T; si ninguno tiene potencial, conserva su código.
   Crea objetos NUEVOS. REGISTRO solo lectura. SQL Server 2016 (nivel 130).
   ===================================================================== */
USE DM_DemandaAcademica;
GO
IF OBJECT_ID('dw.PlanificacionDosCapas322','U') IS NULL
CREATE TABLE dw.PlanificacionDosCapas322(
  Escenario               varchar(40)   NOT NULL,
  PeriodoKey              int           NOT NULL,
  AsignaturaKey           int           NOT NULL,
  Metodo                  varchar(30)   NOT NULL,
  DemandaPotencial        int           NOT NULL,
  DemandaProyectada       decimal(18,4) NOT NULL,
  DemandaPlanificar       decimal(18,4) NOT NULL,
  CuposPlanificados       int           NOT NULL,
  GruposPlanificados      int           NOT NULL,
  CuposAsignadosConocidos int           NOT NULL,
  CuposReserva            int           NOT NULL,
  RealObservado           int           NULL,
  FactorTendencia         decimal(18,6) NULL,
  FechaCalculo            datetime2(0)  NOT NULL CONSTRAINT DF_PDC322_Fecha DEFAULT SYSDATETIME(),
  CONSTRAINT PK_PlanificacionDosCapas322 PRIMARY KEY (Escenario, PeriodoKey, AsignaturaKey)
);
GO
IF OBJECT_ID('etl.usp322_PlanificarDosCapas','P') IS NULL
  EXEC('CREATE PROCEDURE etl.usp322_PlanificarDosCapas AS RETURN 0;');
GO
ALTER PROCEDURE etl.usp322_PlanificarDosCapas
  @Escenario    varchar(40),            -- escenario de demanda potencial (usp310/usp311)
  @PeriodoKey   int,
  @Metodo       varchar(30)    = 'HIBRIDO_BRECHA',
  @Carreras     nvarchar(1000) = NULL,  -- mismo filtro que el escenario potencial; NULL = todas
  @MinimoGrupo  int            = 3,
  @MaximoGrupo  int            = 30,
  @UsarEquivalencias tinyint   = 2,
  @MostrarResultados bit       = 1,
  @Aplicar      bit            = 1
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF @Metodo NOT IN ('HIBRIDO_BRECHA','HIBRIDO_PROP','SNAIVE_TENDENCIA','POTENCIAL')
    THROW 63401, '@Metodo debe ser HIBRIDO_BRECHA, HIBRIDO_PROP, SNAIVE_TENDENCIA o POTENCIAL.', 1;
  IF @MinimoGrupo < 1 OR @MaximoGrupo < @MinimoGrupo THROW 63402, 'Límites de grupo inválidos.', 1;
  IF NOT EXISTS (SELECT 1 FROM dw.DemandaPotencialV2 WHERE Escenario = @Escenario AND PeriodoKey = @PeriodoKey)
    THROW 63403, 'No existe demanda potencial para el escenario y período; ejecute usp310/usp311.', 1;

  /* Calendario: índice = 3 × año + ciclo (mismo criterio que 320) */
  SELECT PeriodoObjetivoKey AS PeriodoKey, 3 * YEAR(FechaInicioObjetivo) + Ciclo AS Indice
  INTO #Cal FROM dw.vwCalendarioDiurnoV2 WHERE FechaInicioObjetivo IS NOT NULL;
  DECLARE @T int = (SELECT Indice FROM #Cal WHERE PeriodoKey = @PeriodoKey);
  IF @T IS NULL THROW 63404, 'El período no está en el calendario diurno.', 1;
  DECLARE @P1 int = (SELECT MIN(PeriodoKey) FROM #Cal WHERE Indice = @T - 1),
          @P3 int = (SELECT MIN(PeriodoKey) FROM #Cal WHERE Indice = @T - 3),
          @P4 int = (SELECT MIN(PeriodoKey) FROM #Cal WHERE Indice = @T - 4);
  IF @P1 IS NULL OR @P3 IS NULL OR @P4 IS NULL
    THROW 63405, 'Faltan los períodos T-1, T-3 o T-4 en el calendario.', 1;

  CREATE TABLE #Filtro(CARRERAS_REL nvarchar(50) COLLATE DATABASE_DEFAULT PRIMARY KEY);
  IF @Carreras IS NOT NULL
    INSERT #Filtro SELECT DISTINCT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Carreras, ',') WHERE LTRIM(RTRIM(value)) <> '';

  /* Historia (y real observado de T, solo para validación) */
  SELECT m.PeriodoKey, m.AsignaturaKey, COUNT(*) AS n
  INTO #Obs
  FROM dw.MatriculaHistorica189 m
  JOIN dw.DimCarrera k ON k.CarreraKey = m.CarreraKey
  WHERE m.CarreraKey IS NOT NULL AND m.PeriodoKey IN (@PeriodoKey, @P1, @P3, @P4)
    AND (@Carreras IS NULL OR EXISTS (SELECT 1 FROM #Filtro f WHERE f.CARRERAS_REL = k.CARRERAS_REL))
  GROUP BY m.PeriodoKey, m.AsignaturaKey;

  DECLARE @Factor float =
    (SELECT CAST(SUM(n) AS float) FROM #Obs WHERE PeriodoKey = @P1)
    / NULLIF((SELECT SUM(n) FROM #Obs WHERE PeriodoKey = @P4), 0);
  SET @Factor = ISNULL(@Factor, 1.0);

  /* Capa 2: potencial y cupos ya asignados a estudiantes conocidos */
  SELECT d.AsignaturaKey, SUM(CONVERT(int, d.DemandaVerificable)) AS POT
  INTO #Pot FROM dw.DemandaPotencialV2 d
  WHERE d.Escenario = @Escenario AND d.PeriodoKey = @PeriodoKey
  GROUP BY d.AsignaturaKey;
  SELECT x.AsignaturaKey, COUNT(*) AS Conocidos
  INTO #Asig FROM dw.AsignacionDemandaV2 x
  WHERE x.Escenario = @Escenario AND x.PeriodoKey = @PeriodoKey AND x.EstadoOferta = 'ASIGNADO'
  GROUP BY x.AsignaturaKey;

  /* Historia T-3, trasladada al código vigente por equivalencias */
  CREATE TABLE #Eq(K1 int NOT NULL, K2 int NOT NULL);
  IF @UsarEquivalencias NOT BETWEEN 0 AND 2 THROW 63406, '@UsarEquivalencias debe ser 0, 1 o 2.', 1;
  IF @UsarEquivalencias >= 1
  BEGIN
    ;WITH E AS (
      SELECT LTRIM(RTRIM(CLASE_REL_EQAS1)) COLLATE DATABASE_DEFAULT AS A,
             LTRIM(RTRIM(CLASE_REL_EQAS2)) COLLATE DATABASE_DEFAULT AS B
      FROM REGISTRO.dbo.EQUIVALENCIA_ASIGNATURA
      WHERE NULLIF(LTRIM(RTRIM(CLASE_REL_EQAS1)), '') IS NOT NULL
        AND NULLIF(LTRIM(RTRIM(CLASE_REL_EQAS2)), '') IS NOT NULL
    ), D AS (SELECT A, B FROM E UNION SELECT B, A FROM E)
    INSERT #Eq(K1, K2)
    SELECT DISTINCT a1.AsignaturaKey, a2.AsignaturaKey
    FROM D JOIN dw.DimAsignatura a1 ON a1.CLASE_REL = D.A
           JOIN dw.DimAsignatura a2 ON a2.CLASE_REL = D.B
    WHERE a1.AsignaturaKey <> a2.AsignaturaKey;
  END;
  IF @UsarEquivalencias = 2
  BEGIN
    ;WITH N AS (
      SELECT AsignaturaKey,
             UPPER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(NombreAsignatura, '  ', ' '), '  ', ' '), '  ', ' '))))
               COLLATE Latin1_General_CI_AI AS Nombre
      FROM dw.DimAsignatura WHERE NULLIF(LTRIM(RTRIM(NombreAsignatura)), '') IS NOT NULL
    )
    INSERT #Eq(K1, K2)
    SELECT DISTINCT n1.AsignaturaKey, n2.AsignaturaKey
    FROM N n1 JOIN N n2 ON n2.Nombre = n1.Nombre AND n2.AsignaturaKey <> n1.AsignaturaKey
    WHERE NOT EXISTS (SELECT 1 FROM #Eq q WHERE q.K1 = n1.AsignaturaKey AND q.K2 = n2.AsignaturaKey);
  END;
  ;WITH H AS (SELECT AsignaturaKey, n FROM #Obs WHERE PeriodoKey = @P3),
  C AS (
    SELECT h.AsignaturaKey AS Origen, h.AsignaturaKey AS Candidato FROM H h
    UNION SELECT h.AsignaturaKey, q.K2 FROM H h JOIN #Eq q ON q.K1 = h.AsignaturaKey
  ), R AS (
    SELECT c.Origen, c.Candidato,
           ROW_NUMBER() OVER (PARTITION BY c.Origen
                              ORDER BY ISNULL(p.POT, 0) DESC,
                                       CASE WHEN c.Candidato = c.Origen THEN 0 ELSE 1 END, c.Candidato) AS rn
    FROM C c LEFT JOIN #Pot p ON p.AsignaturaKey = c.Candidato
  )
  SELECT r.Candidato AS AsignaturaKey, SUM(h.n) AS n,
         SUM(CASE WHEN r.Candidato <> r.Origen THEN h.n ELSE 0 END) AS nTrasladada
  INTO #H3
  FROM H h JOIN R r ON r.Origen = h.AsignaturaKey AND r.rn = 1
  GROUP BY r.Candidato;
  DECLARE @Trasladadas int = (SELECT SUM(nTrasladada) FROM #H3), @HistT3 int = (SELECT SUM(n) FROM #H3);

  ;WITH U AS (
    SELECT AsignaturaKey FROM #Pot WHERE POT > 0
    UNION SELECT AsignaturaKey FROM #H3
    UNION SELECT AsignaturaKey FROM #Obs WHERE PeriodoKey = @PeriodoKey
  )
  SELECT u.AsignaturaKey,
         ISNULL(p.POT, 0) AS POT,
         ISNULL(h.n, 0) * @Factor AS SNT,
         ISNULL(a.Conocidos, 0) AS Conocidos,
         r.n AS RealObs
  INTO #B
  FROM U u
  LEFT JOIN #Pot p ON p.AsignaturaKey = u.AsignaturaKey
  LEFT JOIN #H3 h ON h.AsignaturaKey = u.AsignaturaKey
  LEFT JOIN #Asig a ON a.AsignaturaKey = u.AsignaturaKey
  LEFT JOIN #Obs r ON r.AsignaturaKey = u.AsignaturaKey AND r.PeriodoKey = @PeriodoKey;

  DECLARE @TPOT float = (SELECT SUM(POT) FROM #B), @TSNT float = (SELECT SUM(SNT) FROM #B);

  /* Capa 1: demanda para planificar, cupos y grupos */
  SELECT b.*,
         CASE @Metodo
           WHEN 'POTENCIAL'        THEN CAST(b.POT AS float)
           WHEN 'SNAIVE_TENDENCIA' THEN b.SNT
           WHEN 'HIBRIDO_PROP'     THEN CASE WHEN @TPOT > 0 THEN b.POT * @TSNT / @TPOT ELSE b.SNT END
           ELSE b.POT + CASE WHEN @TSNT > @TPOT AND @TSNT > 0 THEN (@TSNT - @TPOT) * b.SNT / @TSNT ELSE 0 END
         END AS Planificar
  INTO #P FROM #B b;

  SELECT p.*, c.Cupos,
         CASE WHEN c.Cupos < @MinimoGrupo THEN 0 ELSE CEILING(c.Cupos * 1.0 / @MaximoGrupo) END AS Grupos,
         c.Cupos - p.Conocidos AS Reserva
  INTO #R
  FROM #P p
  CROSS APPLY (SELECT CASE WHEN CAST(ROUND(p.Planificar, 0) AS int) > p.Conocidos
                           THEN CAST(ROUND(p.Planificar, 0) AS int) ELSE p.Conocidos END AS Cupos) c;

  IF @Aplicar = 1
  BEGIN
    BEGIN TRAN;
      DELETE FROM dw.PlanificacionDosCapas322 WHERE Escenario = @Escenario AND PeriodoKey = @PeriodoKey;
      INSERT dw.PlanificacionDosCapas322(Escenario, PeriodoKey, AsignaturaKey, Metodo, DemandaPotencial,
             DemandaProyectada, DemandaPlanificar, CuposPlanificados, GruposPlanificados,
             CuposAsignadosConocidos, CuposReserva, RealObservado, FactorTendencia)
      SELECT @Escenario, @PeriodoKey, AsignaturaKey, @Metodo, POT, SNT, Planificar, Cupos, Grupos,
             Conocidos, Reserva, RealObs, @Factor
      FROM #R WHERE Planificar > 0 OR Cupos > 0 OR RealObs IS NOT NULL;
    COMMIT;
  END;

  IF @MostrarResultados = 0 RETURN;
  PRINT '322.A - Resumen de la planificación en dos capas';
  SELECT @Escenario AS Escenario, @PeriodoKey AS PeriodoKey, @Metodo AS Metodo,
         CAST(@Factor AS decimal(18,4)) AS FactorTendencia,
         SUM(POT) AS DemandaPotencial, CAST(SUM(SNT) AS decimal(18,1)) AS DemandaProyectada,
         CAST(SUM(Planificar) AS decimal(18,1)) AS DemandaPlanificar,
         SUM(Cupos) AS CuposPlanificados, SUM(Grupos) AS GruposPlanificados,
         SUM(Conocidos) AS CuposAsignadosConocidos, SUM(Reserva) AS CuposReserva,
         COUNT(CASE WHEN Cupos > 0 THEN 1 END) AS AsignaturasConCupos,
         SUM(RealObs) AS RealObservado, @UsarEquivalencias AS UsaEquivalencias,
         @HistT3 AS HistoriaT3, @Trasladadas AS HistoriaTrasladadaPorEquivalencia
  FROM #R;

  IF EXISTS (SELECT 1 FROM #R WHERE RealObs IS NOT NULL)
  BEGIN
    PRINT '322.B - Validación con la matrícula observada del período (solo si existe)';
    ;WITH V AS (
      SELECT CAST(ISNULL(RealObs, 0) AS float) AS Rr, CAST(Planificar AS float) AS F, Cupos, Grupos,
             CASE WHEN ISNULL(RealObs, 0) < @MinimoGrupo THEN 0
                  ELSE CEILING(ISNULL(RealObs, 0) * 1.0 / @MaximoGrupo) END AS GR
      FROM #R
    )
    SELECT CAST(100.0 * SUM(ABS(Rr - F)) / NULLIF(SUM(Rr), 0) AS decimal(9,2)) AS WAPE_Pct,
           CAST(100.0 * (SUM(F) - SUM(Rr)) / NULLIF(SUM(Rr), 0) AS decimal(9,2)) AS Sesgo_Pct,
           SUM(GR) AS GruposSegunReal, SUM(Grupos) AS GruposPlanificados,
           SUM(ABS(Grupos - GR)) AS ErrorGruposAbs,
           CAST(100.0 * SUM(CASE WHEN (Grupos > 0 OR GR > 0) AND Grupos = GR THEN 1 ELSE 0 END)
                / NULLIF(SUM(CASE WHEN Grupos > 0 OR GR > 0 THEN 1 ELSE 0 END), 0) AS decimal(6,2)) AS PctAsignaturasGruposExactos,
           SUM(CASE WHEN Rr > Cupos THEN Rr - Cupos ELSE 0 END) AS EstudiantesSinCupo,
           SUM(CASE WHEN Cupos > Rr THEN Cupos - Rr ELSE 0 END) AS CuposSobrantes
    FROM V;
  END;

  PRINT '322.C - Planificación por asignatura (primeras 40 por cupos)';
  SELECT TOP (40) a.CLASE_REL AS CodigoAsignatura, a.NombreAsignatura,
         r.POT AS DemandaPotencial, CAST(r.SNT AS decimal(18,1)) AS DemandaProyectada,
         CAST(r.Planificar AS decimal(18,1)) AS DemandaPlanificar,
         r.Cupos AS CuposPlanificados, r.Grupos AS GruposPlanificados,
         r.Conocidos AS CuposAsignadosConocidos, r.Reserva AS CuposReserva, r.RealObs AS RealObservado
  FROM #R r JOIN dw.DimAsignatura a ON a.AsignaturaKey = r.AsignaturaKey
  WHERE r.Cupos > 0
  ORDER BY r.Cupos DESC, a.CLASE_REL;
END;
GO
/* Vista para Apache Superset */
IF OBJECT_ID('bi.vw322_PlanificacionDosCapas','V') IS NULL
  EXEC('CREATE VIEW bi.vw322_PlanificacionDosCapas AS SELECT 1 AS x;');
GO
ALTER VIEW bi.vw322_PlanificacionDosCapas
AS
SELECT p.Escenario, p.PeriodoKey, d.PERIODO_REL AS CodigoPeriodo, p.Metodo,
       a.CLASE_REL AS CodigoAsignatura, a.NombreAsignatura,
       p.DemandaPotencial, p.DemandaProyectada, p.DemandaPlanificar,
       p.CuposPlanificados, p.GruposPlanificados, p.CuposAsignadosConocidos, p.CuposReserva,
       p.RealObservado, p.FactorTendencia, p.FechaCalculo
FROM dw.PlanificacionDosCapas322 p
JOIN dw.DimAsignatura a ON a.AsignaturaKey = p.AsignaturaKey
JOIN dw.DimPeriodo d ON d.PeriodoKey = p.PeriodoKey;
GO
