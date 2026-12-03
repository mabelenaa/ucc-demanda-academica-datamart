/* =====================================================================
   310_ReglasAcademicas_v5.sql   (versión de reglas 310.v5, 24/11/2026)
   Historial: v1 reglas R1-R11 | v2 población MATRICULA y oferta (D-07)
              v3 población CONTINUA y retiros (D-08) | v4 población AUTO
              v5 R13 alineación bloque-cuatrimestre (@AlinearBloqueCiclo)
   Reemplaza a cualquier versión anterior de 310 (los objetos se
   actualizan con ALTER; los datos de escenarios previos se conservan).
   Proyecto: Data Mart UCC Managua

   PROPÓSITO
   Corregir reglas académicas detectadas en la evaluación inicial sin
   alterar el pipeline existente (162-183), que se conserva como línea
   base (v1). Todos los objetos son NUEVOS y se guardan por escenario.

   CORRECCIONES INCORPORADAS (respecto de v1)
   R1  Calendario dinámico: período objetivo, período de referencia y
       fecha de corte se obtienen de dw.vwCalendarioDiurnoV2 (fin del
       período de referencia + 15 días); sin claves fijas 47/48. La
       vista v2 reconoce también los códigos -II/-III-DIURNO (2024).
   R2  Nota efectiva: NOTA_REP_260 / NOTAREP_270 > 0 sustituye a la
       nota final (AC-10).
   R3  Nota mínima: configuración REG_090A -> REG_190A; un valor 0 se
       sustituye por el predeterminado parametrizado (60) y queda
       registrado como PREDETERMINADO_CERO (AC-13). NULL o fuera de
       rango no se sustituye: la relación queda en revisión.
   R4  Prerrequisitos generales: reglas sin carrera aplican a todas las
       carreras (AC-17). Se ignoran autorreferencias.
   R5  Aprobación de prerrequisitos con todo el historial del estudiante,
       no solo con asignaturas del pensum vigente.
   R6  Progresión parametrizable: @BloquesProgresion = 1 reproduce el
       criterio v1 (primer bloque pendiente); 2 incluye el bloque
       siguiente (decisión académica pendiente; permite ejercitar AC-20).
   R7  Población parametrizable: OBJETIVO (criterio vigente, matrícula
       del período objetivo) o ANTERIOR (matrícula del período de
       referencia; escenario ex ante, coherente con la planificación).
       MATRICULA (D-07, flujo institucional): solo estudiantes
       matriculados en el período objetivo según REG_051A (encabezado) +
       REG_050A (obligación, ID_REL), con FECHAREG_051 <= fecha de corte.
       Incluye reingreso y nuevo ingreso; excluye a quien no se matriculó.
       CONTINUA (D-08, criterio del experto de SIAGES, pensado para el
       cambio de año): matriculados en el período objetivo (MATRICULADO)
       más los matriculados en los @PeriodosContinuidad períodos previos
       que aún no se matriculan (CONTINUIDAD), excepto quienes tienen un
       retiro oficial (REG_310A.FECHA_310) posterior a su última
       matrícula y anterior al corte (@ExcluirRetirados = 1). Los
       egresados no generan demanda porque no tienen pendientes.
       La columna TipoPoblacion de DemandaPotencialV2 registra el origen.
       AUTO (regla vigente D-08): CONTINUA en los períodos IC (cambio de
       año) y MATRICULA en IIC/IIIC; el escenario guarda el valor resuelto.
   R12 Carrera ofertada (D-07): @FiltrarOferta = 1 conserva solo carreras
       con arancel vigente en REG_110A/REG_100A (sede 01, turno 5) cuyo
       punto medio de vigencia cae dentro del período objetivo. Si el
       período no tiene arancel, no se filtra y se informa (310.F).
   R13 Alineación bloque-cuatrimestre (D-09, evidencia 345): cada bloque
       del pensum se oferta en su cuatrimestre (bloque 1 = IC, 2 = IIC,
       3 = IIIC). @AlinearBloqueCiclo: 0 = sin alinear (comportamiento
       previo); 1 = filtro: las asignaturas de otro bloque pasan a
       BLOQUE_NO_OFERTADO; 2 = progresión por ciclo: el primer pendiente
       se busca solo entre asignaturas del bloque del ciclo y la demanda
       es el primer año pendiente de ese bloque.
   R8  Muestra parametrizable por carreras (@Carreras, códigos
       CARRERAS_REL separados por coma; NULL = todas).
   R9  Validación externa: cada relación registra si el estudiante se
       inscribió realmente en la asignatura en el período objetivo
       (precisión y exhaustividad de la demanda potencial).
   R10 Máximo de carga (AC-20) en la distribución, filtrando la ficha
       por sede 01 y turno 5; las incidencias no detienen el proceso:
       se registran como SIN_LIMITE_RESUELTO sin introducir valores
       predeterminados.
   R11 Mínimo y máximo de grupo parametrizados y validados con los
       mismos valores en distribución y auditoría.

   NO INCORPORADO (requiere decisión institucional)
   - Equivalencias (EQUIVALENCIA_ASIGNATURA) y reconocimiento APE.
   - Semántica OR de prerrequisitos (se mantiene AND).
   - Convalidación como aprobación de prerrequisito: parámetro
     @ConvalidacionAprueba (por omisión 0, criterio conservador).

   COMPATIBILIDAD: SQL Server 2016 (requiere nivel de compatibilidad 130
   por STRING_SPLIT). REGISTRO/SIAGES solo lectura.
   REQUISITO PREVIO: ejecutar 300_Diagnostico_SoloLectura.sql y confirmar
   que NOTA_REP_260 y NOTAREP_270 existen (300.2).
   REVERSIÓN: script 319_Reversion_V2.sql (elimina solo objetos v2).
   ===================================================================== */
USE DM_DemandaAcademica;
GO

/* ---------------- 0. Calendario v2 (corrige la omisión de períodos) ---
   dw.vwCalendarioDiurnoManagua solo reconoce los códigos -IC/-IIC/-IIIC.
   Los períodos 2024-II-DIURNO (38) y 2024-III-DIURNO (39) quedan fuera, y
   el período de referencia de 2025-IC resulta 2024-IC (37) en lugar de
   2024-III (39). Esta vista reconoce ambas nomenclaturas. Es un objeto
   nuevo; la vista original no se modifica. */
IF OBJECT_ID('dw.vwCalendarioDiurnoV2','V') IS NULL
  EXEC('CREATE VIEW dw.vwCalendarioDiurnoV2 AS SELECT 1 AS x;');
GO
ALTER VIEW dw.vwCalendarioDiurnoV2
AS
WITH Periodos AS (
    SELECT d.PeriodoKey,
           CONVERT(nvarchar(60), RTRIM(d.PERIODO_REL)) AS CodigoPeriodo,
           d.FechaInicio, d.FechaFin,
           CASE WHEN d.PERIODO_REL LIKE '[12][0-9][0-9][0-9]-IC-DIURNO'   OR d.PERIODO_REL LIKE '[12][0-9][0-9][0-9]-I-DIURNO'   THEN 1
                WHEN d.PERIODO_REL LIKE '[12][0-9][0-9][0-9]-IIC-DIURNO'  OR d.PERIODO_REL LIKE '[12][0-9][0-9][0-9]-II-DIURNO'  THEN 2
                WHEN d.PERIODO_REL LIKE '[12][0-9][0-9][0-9]-IIIC-DIURNO' OR d.PERIODO_REL LIKE '[12][0-9][0-9][0-9]-III-DIURNO' THEN 3 END AS Ciclo
    FROM dw.DimPeriodo AS d
), Ordenados AS (
    SELECT p.*,
           ROW_NUMBER()          OVER (ORDER BY p.FechaInicio, p.Ciclo, p.PeriodoKey) AS OrdenCronologico,
           LAG(p.PeriodoKey)     OVER (ORDER BY p.FechaInicio, p.Ciclo, p.PeriodoKey) AS PeriodoReferenciaKey,
           LAG(p.CodigoPeriodo)  OVER (ORDER BY p.FechaInicio, p.Ciclo, p.PeriodoKey) AS PeriodoReferencia,
           LAG(p.FechaFin)       OVER (ORDER BY p.FechaInicio, p.Ciclo, p.PeriodoKey) AS FechaFinReferencia,
           LAG(p.FechaInicio)    OVER (ORDER BY p.FechaInicio, p.Ciclo, p.PeriodoKey) AS FechaInicioReferencia
    FROM Periodos p WHERE p.Ciclo IS NOT NULL
)
SELECT o.PeriodoKey AS PeriodoObjetivoKey, o.CodigoPeriodo AS PeriodoObjetivo,
       o.FechaInicio AS FechaInicioObjetivo, o.FechaFin AS FechaFinObjetivo,
       o.PeriodoReferenciaKey, o.PeriodoReferencia, o.FechaFinReferencia,
       DATEADD(DAY, 15, o.FechaFinReferencia) AS FechaCorteAcademica,
       o.OrdenCronologico, o.Ciclo,
       CASE WHEN o.FechaInicio IS NULL OR o.FechaFin IS NULL THEN N'FECHAS_OBJETIVO_INCOMPLETAS'
            WHEN o.FechaInicio > o.FechaFin THEN N'FECHAS_OBJETIVO_INVALIDAS'
            WHEN o.PeriodoReferenciaKey IS NULL THEN N'SIN_REFERENCIA'
            WHEN o.FechaFinReferencia IS NULL THEN N'FECHAS_REFERENCIA_INCOMPLETAS'
            WHEN o.FechaFinReferencia >= o.FechaInicio THEN N'SOLAPAMIENTO_PERIODOS'
            ELSE N'CALENDARIO_VALIDO' END AS EstadoCalendario
FROM Ordenados o;
GO

/* --------------------------- 1. Tablas ------------------------------ */
IF OBJECT_ID('dw.EscenarioDemandaV2','U') IS NULL
CREATE TABLE dw.EscenarioDemandaV2(
  Escenario                varchar(40)   NOT NULL,
  PeriodoKey               int           NOT NULL,
  CodigoPeriodo            nvarchar(60)  NOT NULL,
  FechaCorte               date          NOT NULL,
  Poblacion                varchar(10)   NOT NULL,
  PeriodoPoblacionKey      int           NOT NULL,
  BloquesProgresion        tinyint       NOT NULL,
  Carreras                 nvarchar(1000) NULL,
  NotaMinimaPredeterminada decimal(9,4)  NOT NULL,
  ConvalidacionAprueba     bit           NOT NULL,
  MinimoGrupo              int           NULL,
  MaximoGrupo              int           NULL,
  VersionReglas            varchar(20)   NOT NULL,
  FechaCalculo             datetime2(0)  NOT NULL CONSTRAINT DF_EscV2_Fecha DEFAULT SYSDATETIME(),
  CONSTRAINT PK_EscenarioDemandaV2 PRIMARY KEY (Escenario, PeriodoKey),
  CONSTRAINT CK_EscV2_Poblacion CHECK (Poblacion IN ('OBJETIVO','ANTERIOR','MATRICULA','CONTINUA')),
  CONSTRAINT CK_EscV2_Bloques CHECK (BloquesProgresion BETWEEN 1 AND 3)
);
GO
IF OBJECT_ID('dw.DemandaPotencialV2','U') IS NULL
CREATE TABLE dw.DemandaPotencialV2(
  Escenario                varchar(40)  NOT NULL,
  PeriodoKey               int          NOT NULL,
  EstudianteKey            int          NOT NULL,
  CarreraKey               int          NOT NULL,
  PensumKey                int          NOT NULL,
  AsignaturaKey            int          NOT NULL,
  OrdenCurricular          int          NULL,
  PrimerOrdenPendiente     int          NULL,
  NotaEfectivaMaxima       decimal(18,4) NULL,
  UmbralAplicado           decimal(9,4) NULL,
  OrigenUmbral             varchar(30)  NOT NULL,
  AprobadaPorReparacion    bit          NOT NULL,
  Convalidada              bit          NOT NULL,
  PrerequisitosAplicables  int          NOT NULL,
  PrerequisitosGenerales   int          NOT NULL,
  PrerequisitosNoAprobados int          NOT NULL,
  EstadoRegla              varchar(40)  NOT NULL,
  DemandaVerificable       bit          NOT NULL,
  InscritaEnObjetivo       bit          NOT NULL,
  TipoPoblacion            varchar(12)  NULL,
  FechaCalculo             datetime2(0) NOT NULL CONSTRAINT DF_DPV2_Fecha DEFAULT SYSDATETIME(),
  CONSTRAINT PK_DemandaPotencialV2 PRIMARY KEY (Escenario, PeriodoKey, EstudianteKey, AsignaturaKey)
);
GO
IF OBJECT_ID('dw.AsignacionDemandaV2','U') IS NULL
CREATE TABLE dw.AsignacionDemandaV2(
  Escenario               varchar(40)  NOT NULL,
  PeriodoKey              int          NOT NULL,
  EstudianteKey           int          NOT NULL,
  CarreraKey              int          NOT NULL,
  AsignaturaKey           int          NOT NULL,
  Prioridad               int          NOT NULL,
  MaximoAsignaturas       int          NULL,
  ArancelFicha            nvarchar(50) NULL,
  IncidenciaLimite        varchar(40)  NULL,
  NumeroGrupo             int          NULL,
  TotalDemandaAsignatura  int          NOT NULL,
  GruposAsignatura        int          NOT NULL,
  CuposGrupo              int          NULL,
  EstadoOferta            varchar(40)  NOT NULL,
  FechaCalculo            datetime2(0) NOT NULL CONSTRAINT DF_ADV2_Fecha DEFAULT SYSDATETIME(),
  CONSTRAINT PK_AsignacionDemandaV2 PRIMARY KEY (Escenario, PeriodoKey, EstudianteKey, AsignaturaKey),
  CONSTRAINT CK_ADV2_Estado CHECK (EstadoOferta IN ('ASIGNADO','BAJO_MINIMO','EXCEDE_MAXIMO_ASIGNATURAS','SIN_LIMITE_RESUELTO')),
  CONSTRAINT CK_ADV2_Grupo CHECK ((EstadoOferta = 'ASIGNADO' AND NumeroGrupo IS NOT NULL) OR (EstadoOferta <> 'ASIGNADO' AND NumeroGrupo IS NULL))
);
GO

/* Migración: amplía el dominio de Poblacion en instalaciones previas */
IF EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_EscV2_Poblacion'
           AND definition NOT LIKE '%CONTINUA%')
BEGIN
  ALTER TABLE dw.EscenarioDemandaV2 DROP CONSTRAINT CK_EscV2_Poblacion;
  ALTER TABLE dw.EscenarioDemandaV2 ADD CONSTRAINT CK_EscV2_Poblacion
    CHECK (Poblacion IN ('OBJETIVO','ANTERIOR','MATRICULA','CONTINUA'));
END;
GO
/* Migración: columna de origen de la población (no destructiva) */
IF COL_LENGTH('dw.DemandaPotencialV2', 'TipoPoblacion') IS NULL
  ALTER TABLE dw.DemandaPotencialV2 ADD TipoPoblacion varchar(12) NULL;
GO

/* ------------------ 2. Cálculo de demanda potencial ----------------- */
IF OBJECT_ID('etl.usp310_CalcularDemandaPotencialV2','P') IS NULL
  EXEC('CREATE PROCEDURE etl.usp310_CalcularDemandaPotencialV2 AS RETURN 0;');
GO
ALTER PROCEDURE etl.usp310_CalcularDemandaPotencialV2
  @Escenario                varchar(40),
  @PeriodoKey               int,
  @FechaCorte               date          = NULL,
  @Poblacion                varchar(10)   = 'OBJETIVO',
  @BloquesProgresion        tinyint       = 1,
  @Carreras                 nvarchar(1000) = NULL,
  @NotaMinimaPredeterminada decimal(9,4)  = 60,
  @ConvalidacionAprueba     bit           = 0,
  @FiltrarOferta            bit           = 0,
  @PeriodosContinuidad      tinyint       = 1,
  @ExcluirRetirados         bit           = 1,
  @AlinearBloqueCiclo       tinyint       = 0,
  @Aplicar                  bit           = 1
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  DECLARE @Version varchar(20) = '310.v5';
  DECLARE @Orden int, @RetiradosExcluidos int = 0, @Ciclo tinyint;
  DECLARE @IniObj date, @FinObj date, @CarrerasOfertadas int = NULL, @EstExcluidosOferta int = 0;
  DECLARE @CodigoObjetivo nvarchar(60), @PeriodoRefKey int, @CodigoRef nvarchar(60),
          @CorteCalendario date, @EstadoCalendario nvarchar(40),
          @PeriodoPoblacionKey int, @CodigoPoblacion nvarchar(60);

  IF @Escenario IS NULL OR LTRIM(RTRIM(@Escenario)) = '' THROW 63101, 'Indique @Escenario.', 1;
  IF @Poblacion NOT IN ('OBJETIVO','ANTERIOR','MATRICULA','CONTINUA','AUTO') THROW 63102, '@Poblacion debe ser OBJETIVO, ANTERIOR, MATRICULA, CONTINUA o AUTO.', 1;
  IF @PeriodosContinuidad NOT BETWEEN 1 AND 3 THROW 63107, '@PeriodosContinuidad debe estar entre 1 y 3.', 1;
  IF @AlinearBloqueCiclo NOT BETWEEN 0 AND 2 THROW 63108, '@AlinearBloqueCiclo debe ser 0, 1 o 2.', 1;
  IF @BloquesProgresion NOT BETWEEN 1 AND 3 THROW 63103, '@BloquesProgresion debe estar entre 1 y 3.', 1;

  /* R1. Calendario dinámico */
  SELECT @CodigoObjetivo = LTRIM(RTRIM(PeriodoObjetivo)), @PeriodoRefKey = PeriodoReferenciaKey,
         @CodigoRef = LTRIM(RTRIM(PeriodoReferencia)), @CorteCalendario = FechaCorteAcademica,
         @EstadoCalendario = EstadoCalendario,
         @IniObj = FechaInicioObjetivo, @FinObj = FechaFinObjetivo, @Orden = OrdenCronologico, @Ciclo = Ciclo,
         @Poblacion = CASE WHEN @Poblacion = 'AUTO' THEN CASE WHEN Ciclo = 1 THEN 'CONTINUA' ELSE 'MATRICULA' END
                           ELSE @Poblacion END
  FROM dw.vwCalendarioDiurnoV2 WHERE PeriodoObjetivoKey = @PeriodoKey;
  IF @CodigoObjetivo IS NULL THROW 63104, 'El período no es un cuatrimestre diurno regular del calendario.', 1;
  SET @FechaCorte = ISNULL(@FechaCorte, @CorteCalendario);
  IF @FechaCorte IS NULL THROW 63105, 'No fue posible determinar la fecha de corte; indíquela explícitamente.', 1;
  IF @Poblacion = 'ANTERIOR' AND @PeriodoRefKey IS NULL THROW 63106, 'El período no tiene período de referencia.', 1;
  SELECT @PeriodoPoblacionKey = CASE WHEN @Poblacion = 'ANTERIOR' THEN @PeriodoRefKey ELSE @PeriodoKey END,
         @CodigoPoblacion     = CASE WHEN @Poblacion = 'ANTERIOR' THEN @CodigoRef ELSE @CodigoObjetivo END;

  /* R8. Filtro de carreras */
  CREATE TABLE #Filtro(CARRERAS_REL nvarchar(50) COLLATE DATABASE_DEFAULT PRIMARY KEY);
  IF @Carreras IS NOT NULL
    INSERT #Filtro SELECT DISTINCT LTRIM(RTRIM(value)) FROM STRING_SPLIT(@Carreras, ',') WHERE LTRIM(RTRIM(value)) <> '';

  /* R7. Población activa */
  CREATE TABLE #Activos(ID_REL nvarchar(50) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY,
                         Tipo varchar(12) NULL);
  IF @Poblacion IN ('MATRICULA','CONTINUA')
    INSERT #Activos(ID_REL, Tipo)
    SELECT DISTINCT LTRIM(RTRIM(o.ID_REL)) COLLATE DATABASE_DEFAULT, 'MATRICULADO'
    FROM REGISTRO.dbo.REG_051A m
    JOIN REGISTRO.dbo.REG_050A o ON o.OBLIGACION_REL = m.OBLIGACION_REL
    WHERE o.ID_REL IS NOT NULL
      AND LTRIM(RTRIM(m.PERIODO_REL)) COLLATE DATABASE_DEFAULT = @CodigoObjetivo
      AND m.FECHAREG_051 < DATEADD(day, 1, @FechaCorte);
  ELSE
    INSERT #Activos(ID_REL, Tipo)
    SELECT DISTINCT LTRIM(RTRIM(x.ID_REL)) COLLATE DATABASE_DEFAULT, NULL
    FROM (SELECT ID_REL FROM REGISTRO.dbo.REG_260A WHERE PERIODO_REL = @CodigoPoblacion COLLATE DATABASE_DEFAULT
          UNION ALL
          SELECT ID_REL FROM REGISTRO.dbo.REG_270A WHERE PERIODO_REL = @CodigoPoblacion COLLATE DATABASE_DEFAULT) x
    WHERE x.ID_REL IS NOT NULL;

  /* D-08. Continuidad: matriculados en períodos previos sin matrícula aún en T */
  IF @Poblacion = 'CONTINUA'
  BEGIN
    CREATE TABLE #Cont(ID_REL nvarchar(50) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY,
                       UltimaMatricula datetime NULL, Retirado bit NOT NULL);
    ;WITH Prev AS (
      SELECT TOP (@PeriodosContinuidad) LTRIM(RTRIM(PeriodoObjetivo)) AS Codigo
      FROM dw.vwCalendarioDiurnoV2 WHERE OrdenCronologico < @Orden
      ORDER BY OrdenCronologico DESC
    ), M AS (
      SELECT LTRIM(RTRIM(o.ID_REL)) COLLATE DATABASE_DEFAULT AS ID_REL, MAX(m.FECHAREG_051) AS UltimaMatricula
      FROM REGISTRO.dbo.REG_051A m
      JOIN REGISTRO.dbo.REG_050A o ON o.OBLIGACION_REL = m.OBLIGACION_REL
      JOIN Prev p ON p.Codigo = LTRIM(RTRIM(m.PERIODO_REL)) COLLATE DATABASE_DEFAULT
      WHERE o.ID_REL IS NOT NULL AND m.FECHAREG_051 < DATEADD(day, 1, @FechaCorte)
      GROUP BY LTRIM(RTRIM(o.ID_REL)) COLLATE DATABASE_DEFAULT
    )
    INSERT #Cont(ID_REL, UltimaMatricula, Retirado)
    SELECT M.ID_REL, M.UltimaMatricula,
           CASE WHEN EXISTS (SELECT 1 FROM REGISTRO.dbo.REG_310A r
                             WHERE LTRIM(RTRIM(r.ID_REL)) COLLATE DATABASE_DEFAULT = M.ID_REL
                               AND r.FECHA_310 >= M.UltimaMatricula
                               AND r.FECHA_310 < DATEADD(day, 1, @FechaCorte)) THEN 1 ELSE 0 END
    FROM M
    WHERE NOT EXISTS (SELECT 1 FROM #Activos a WHERE a.ID_REL = M.ID_REL);
    SELECT @RetiradosExcluidos = COUNT(*) FROM #Cont WHERE Retirado = 1 AND @ExcluirRetirados = 1;
    INSERT #Activos(ID_REL, Tipo)
    SELECT ID_REL, 'CONTINUIDAD' FROM #Cont WHERE @ExcluirRetirados = 0 OR Retirado = 0;
  END;

  /* R12. Carreras ofertadas (arancel vigente, sede 01, turno 5) */
  CREATE TABLE #Ofertadas(CARRERAS_REL nvarchar(50) COLLATE DATABASE_DEFAULT NOT NULL PRIMARY KEY);
  IF @FiltrarOferta = 1
  BEGIN
    INSERT #Ofertadas(CARRERAS_REL)
    SELECT DISTINCT LTRIM(RTRIM(d.CARRERAS_REL)) COLLATE DATABASE_DEFAULT
    FROM REGISTRO.dbo.REG_100A a
    JOIN REGISTRO.dbo.REG_110A d ON d.ARANCEL_REL = a.ARANCEL_REL
    WHERE LTRIM(RTRIM(a.SUCURSAL_REL)) = '01' AND TRY_CONVERT(int, a.TURNO_100) = 5
      AND d.CARRERAS_REL IS NOT NULL
      AND DATEADD(day, DATEDIFF(day, a.FECHAI_100, a.FECHAF_100) / 2, a.FECHAI_100) BETWEEN @IniObj AND @FinObj;
    SET @CarrerasOfertadas = @@ROWCOUNT;
    IF @CarrerasOfertadas = 0 SET @FiltrarOferta = 0;  -- sin arancel: no se filtra (se informa en 310.F)
  END;

  /* R9. Inscripciones reales del período objetivo (validación externa) */
  SELECT DISTINCT LTRIM(RTRIM(x.ID_REL)) COLLATE DATABASE_DEFAULT AS ID_REL,
                  LTRIM(RTRIM(x.CLASE_REL)) COLLATE DATABASE_DEFAULT AS CLASE_REL
  INTO #InscritasObjetivo
  FROM (SELECT ID_REL, CLASE_REL FROM REGISTRO.dbo.REG_260A WHERE PERIODO_REL = @CodigoObjetivo COLLATE DATABASE_DEFAULT
        UNION ALL
        SELECT ID_REL, CLASE_REL FROM REGISTRO.dbo.REG_270A WHERE PERIODO_REL = @CodigoObjetivo COLLATE DATABASE_DEFAULT) x
  WHERE x.ID_REL IS NOT NULL AND x.CLASE_REL IS NOT NULL;
  CREATE UNIQUE CLUSTERED INDEX IX_InscObj ON #InscritasObjetivo(ID_REL, CLASE_REL);

  /* Cohorte: ficha de sede 01 y turno 5, con carrera y pensum en las dimensiones */
  SELECT e.EstudianteKey, c.CarreraKey, p.PensumKey, a.ID_REL,
         c.CARRERAS_REL, LTRIM(RTRIM(r.PENSUM_REL)) COLLATE DATABASE_DEFAULT AS PENSUM_REL,
         ROW_NUMBER() OVER (PARTITION BY e.EstudianteKey, c.CarreraKey ORDER BY p.PensumKey DESC) AS rn
  INTO #Cohorte0
  FROM REGISTRO.dbo.REG_010A r
  JOIN #Activos a ON a.ID_REL = LTRIM(RTRIM(r.ID_REL)) COLLATE DATABASE_DEFAULT
  JOIN dw.DimEstudiante e ON e.ID_REL = a.ID_REL
  JOIN dw.DimCarrera c ON c.CARRERAS_REL = LTRIM(RTRIM(r.CARRERAS_REL)) COLLATE DATABASE_DEFAULT
  JOIN dw.DimPensum p ON p.PENSUM_REL = LTRIM(RTRIM(r.PENSUM_REL)) COLLATE DATABASE_DEFAULT AND p.CarreraKey = c.CarreraKey
  WHERE LTRIM(RTRIM(r.SUCURSAL_REL)) = '01' AND TRY_CONVERT(int, r.TURNO_010) = 5
    AND (@Carreras IS NULL OR EXISTS (SELECT 1 FROM #Filtro f WHERE f.CARRERAS_REL = c.CARRERAS_REL));
  IF @FiltrarOferta = 1
  BEGIN
    SELECT @EstExcluidosOferta = COUNT(DISTINCT EstudianteKey) FROM #Cohorte0 k
    WHERE NOT EXISTS (SELECT 1 FROM #Ofertadas o WHERE o.CARRERAS_REL = k.CARRERAS_REL);
    DELETE k FROM #Cohorte0 k
    WHERE NOT EXISTS (SELECT 1 FROM #Ofertadas o WHERE o.CARRERAS_REL = k.CARRERAS_REL);
  END;
  DECLARE @FichasMultiples int = (SELECT COUNT(*) FROM #Cohorte0 WHERE rn > 1);
  SELECT EstudianteKey, CarreraKey, PensumKey, ID_REL, CARRERAS_REL, PENSUM_REL
  INTO #Cohorte FROM #Cohorte0 WHERE rn = 1;
  CREATE UNIQUE CLUSTERED INDEX IX_Cohorte ON #Cohorte(EstudianteKey, CarreraKey);
  SELECT DISTINCT ID_REL INTO #Ids FROM #Cohorte;
  CREATE UNIQUE CLUSTERED INDEX IX_Ids ON #Ids(ID_REL);

  /* AC-02: fichas activas excluidas por no existir en las dimensiones */
  SELECT LTRIM(RTRIM(r.CARRERAS_REL)) AS CodigoCarrera, COUNT(DISTINCT a.ID_REL) AS EstudiantesExcluidos,
         CASE WHEN NOT EXISTS (SELECT 1 FROM dw.DimCarrera c WHERE c.CARRERAS_REL = LTRIM(RTRIM(r.CARRERAS_REL)) COLLATE DATABASE_DEFAULT)
              THEN 'CARRERA_NO_EN_DIMENSION' ELSE 'ESTUDIANTE_O_PENSUM_NO_EN_DIMENSION' END AS Motivo
  INTO #ExcluidasDimension
  FROM REGISTRO.dbo.REG_010A r
  JOIN #Activos a ON a.ID_REL = LTRIM(RTRIM(r.ID_REL)) COLLATE DATABASE_DEFAULT
  WHERE LTRIM(RTRIM(r.SUCURSAL_REL)) = '01' AND TRY_CONVERT(int, r.TURNO_010) = 5
    AND @Carreras IS NULL
    AND NOT EXISTS (SELECT 1 FROM #Cohorte k WHERE k.ID_REL = a.ID_REL AND k.CARRERAS_REL = LTRIM(RTRIM(r.CARRERAS_REL)) COLLATE DATABASE_DEFAULT)
  GROUP BY LTRIM(RTRIM(r.CARRERAS_REL));

  /* Currículo individual (AC-05, AC-06) */
  SELECT k.EstudianteKey, k.CarreraKey, k.PensumKey, k.ID_REL, k.CARRERAS_REL,
         a.AsignaturaKey, a.CLASE_REL,
         MIN(TRY_CONVERT(int, d.ANO_DP)) AS Anio, MIN(TRY_CONVERT(int, d.BLOQUE_DP)) AS Bloque
  INTO #Curriculo
  FROM #Cohorte k
  JOIN REGISTRO.dbo.DETALLE_PENSUM d ON LTRIM(RTRIM(d.PENSUM_REL)) COLLATE DATABASE_DEFAULT = k.PENSUM_REL
  JOIN dw.DimAsignatura a ON a.CLASE_REL = LTRIM(RTRIM(d.CLASE_REL)) COLLATE DATABASE_DEFAULT
  GROUP BY k.EstudianteKey, k.CarreraKey, k.PensumKey, k.ID_REL, k.CARRERAS_REL, a.AsignaturaKey, a.CLASE_REL;
  CREATE UNIQUE CLUSTERED INDEX IX_Curriculo ON #Curriculo(EstudianteKey, CarreraKey, AsignaturaKey);

  /* Períodos con notas disponibles al corte: fin + 15 días <= corte (AC-12) */
  SELECT DISTINCT LTRIM(RTRIM(PERIODO_REL)) COLLATE DATABASE_DEFAULT AS PERIODO_REL
  INTO #Maduros FROM dw.DimPeriodo
  WHERE FechaFin IS NOT NULL AND DATEADD(day, 15, FechaFin) <= @FechaCorte;
  CREATE UNIQUE CLUSTERED INDEX IX_Maduros ON #Maduros(PERIODO_REL);

  /* R2. Historial con nota efectiva (reparación) */
  SELECT h.ID_REL, h.CLASE_REL,
         MAX(CASE WHEN h.NotaEfectiva BETWEEN 0 AND 100 THEN h.NotaEfectiva END) AS NotaEfectivaMax,
         MAX(CASE WHEN h.NotaFinal    BETWEEN 0 AND 100 THEN h.NotaFinal    END) AS NotaFinalMax,
         MAX(CASE WHEN h.Convalida <> N'' THEN 1 ELSE 0 END) AS Convalidada,
         MAX(CASE WHEN h.NotaEfectiva < 0 OR h.NotaEfectiva > 100 THEN 1 ELSE 0 END) AS CodigoEspecial
  INTO #Historial
  FROM (
    SELECT LTRIM(RTRIM(x.ID_REL)) COLLATE DATABASE_DEFAULT AS ID_REL,
           LTRIM(RTRIM(x.CLASE_REL)) COLLATE DATABASE_DEFAULT AS CLASE_REL,
           TRY_CONVERT(decimal(18,4), x.NOTAFINAL_260) AS NotaFinal,
           CASE WHEN TRY_CONVERT(decimal(18,4), x.NOTA_REP_260) > 0
                THEN TRY_CONVERT(decimal(18,4), x.NOTA_REP_260)
                ELSE TRY_CONVERT(decimal(18,4), x.NOTAFINAL_260) END AS NotaEfectiva,
           LTRIM(RTRIM(ISNULL(CONVERT(nvarchar(100), x.CONVALIDA_260), N''))) COLLATE DATABASE_DEFAULT AS Convalida
    FROM REGISTRO.dbo.REG_260A x
    JOIN #Maduros m ON m.PERIODO_REL = LTRIM(RTRIM(x.PERIODO_REL)) COLLATE DATABASE_DEFAULT
    JOIN #Ids i ON i.ID_REL = LTRIM(RTRIM(x.ID_REL)) COLLATE DATABASE_DEFAULT
    UNION ALL
    SELECT LTRIM(RTRIM(x.ID_REL)) COLLATE DATABASE_DEFAULT,
           LTRIM(RTRIM(x.CLASE_REL)) COLLATE DATABASE_DEFAULT,
           TRY_CONVERT(decimal(18,4), x.NOTAFINAL_270),
           CASE WHEN TRY_CONVERT(decimal(18,4), x.NOTAREP_270) > 0
                THEN TRY_CONVERT(decimal(18,4), x.NOTAREP_270)
                ELSE TRY_CONVERT(decimal(18,4), x.NOTAFINAL_270) END,
           CAST(N'' AS nvarchar(100)) COLLATE DATABASE_DEFAULT
    FROM REGISTRO.dbo.REG_270A x
    JOIN #Maduros m ON m.PERIODO_REL = LTRIM(RTRIM(x.PERIODO_REL)) COLLATE DATABASE_DEFAULT
    JOIN #Ids i ON i.ID_REL = LTRIM(RTRIM(x.ID_REL)) COLLATE DATABASE_DEFAULT
  ) h
  WHERE h.CLASE_REL IS NOT NULL
  GROUP BY h.ID_REL, h.CLASE_REL;
  CREATE UNIQUE CLUSTERED INDEX IX_Historial ON #Historial(ID_REL, CLASE_REL);

  /* R3. Umbral por carrera */
  SELECT k.CarreraKey,
         MAX(TRY_CONVERT(decimal(9,4), f.NOTA_MIN_APROB_090)) AS Bruta,
         COUNT(DISTINCT TRY_CONVERT(decimal(9,4), f.NOTA_MIN_APROB_090)) AS Distintas
  INTO #UmbralBruto
  FROM (SELECT DISTINCT CarreraKey, CARRERAS_REL FROM #Cohorte) k
  LEFT JOIN REGISTRO.dbo.REG_090A r ON LTRIM(RTRIM(r.CARRERAS_REL)) COLLATE DATABASE_DEFAULT = k.CARRERAS_REL
  LEFT JOIN REGISTRO.dbo.REG_190A f ON LTRIM(RTRIM(f.FACULTAD_REL)) = LTRIM(RTRIM(r.FACULTAD_REL))
  GROUP BY k.CarreraKey;
  SELECT CarreraKey,
         CAST(CASE WHEN Distintas > 1 THEN NULL
                   WHEN Bruta BETWEEN 1 AND 100 THEN Bruta
                   WHEN Bruta = 0 THEN @NotaMinimaPredeterminada END AS decimal(9,4)) AS Umbral,
         CAST(CASE WHEN Distintas > 1 THEN 'AMBIGUO'
                   WHEN Bruta BETWEEN 1 AND 100 THEN 'CONFIGURADO'
                   WHEN Bruta = 0 THEN 'PREDETERMINADO_CERO'
                   WHEN Bruta IS NULL THEN 'SIN_CONFIGURACION'
                   ELSE 'FUERA_DE_RANGO' END AS varchar(30)) AS Origen
  INTO #Umbral FROM #UmbralBruto;

  /* Estado académico de cada asignatura cursada, por estudiante y carrera */
  SELECT k.EstudianteKey, k.CarreraKey, h.CLASE_REL, h.NotaEfectivaMax,
         CAST(CASE WHEN u.Umbral IS NOT NULL AND h.NotaEfectivaMax >= u.Umbral THEN 1 ELSE 0 END AS bit) AS Aprobada,
         CAST(CASE WHEN u.Umbral IS NOT NULL AND h.NotaEfectivaMax >= u.Umbral
                    AND ISNULL(h.NotaFinalMax, -1) < u.Umbral THEN 1 ELSE 0 END AS bit) AS PorReparacion,
         CAST(h.Convalidada AS bit) AS Convalidada, CAST(h.CodigoEspecial AS bit) AS CodigoEspecial
  INTO #Estado
  FROM #Cohorte k
  JOIN #Historial h ON h.ID_REL = k.ID_REL
  LEFT JOIN #Umbral u ON u.CarreraKey = k.CarreraKey;
  CREATE UNIQUE CLUSTERED INDEX IX_Estado ON #Estado(EstudianteKey, CarreraKey, CLASE_REL);

  /* R4. Catálogo de prerrequisitos (específicos + generales) */
  SELECT DISTINCT LTRIM(RTRIM(x.CLASE_REL)) COLLATE DATABASE_DEFAULT AS CLASE_REL,
         NULLIF(LTRIM(RTRIM(x.CARRERAS_REL)), '') COLLATE DATABASE_DEFAULT AS CARRERAS_REL,
         LTRIM(RTRIM(x.CLASE_PREREQUISITO)) COLLATE DATABASE_DEFAULT AS PRE
  INTO #Prereq
  FROM (SELECT CLASE_REL, CARRERAS_REL, CLASE_PREREQUISITO FROM REGISTRO.dbo.PREREQUISITOS
        UNION ALL
        SELECT CLASE_REL, CARRERAS_REL, CLASE_PREREQUISITO FROM REGISTRO.dbo.prerequisitosnew) x
  WHERE NULLIF(LTRIM(RTRIM(x.CLASE_REL)), '') IS NOT NULL
    AND NULLIF(LTRIM(RTRIM(x.CLASE_PREREQUISITO)), '') IS NOT NULL
    AND LTRIM(RTRIM(x.CLASE_REL)) <> LTRIM(RTRIM(x.CLASE_PREREQUISITO));
  CREATE CLUSTERED INDEX IX_Prereq ON #Prereq(CLASE_REL, CARRERAS_REL);

  /* R5. Evaluación de prerrequisitos con todo el historial */
  SELECT k.EstudianteKey, k.CarreraKey, k.AsignaturaKey,
         COUNT(DISTINCT p.PRE) AS Aplicables,
         COUNT(DISTINCT CASE WHEN p.CARRERAS_REL IS NULL THEN p.PRE END) AS Generales,
         COUNT(DISTINCT CASE WHEN p.PRE IS NOT NULL
                              AND ISNULL(s.Aprobada, 0) = 0
                              AND NOT (@ConvalidacionAprueba = 1 AND ISNULL(s.Convalidada, 0) = 1)
                             THEN p.PRE END) AS NoAprobados
  INTO #Req
  FROM #Curriculo k
  LEFT JOIN #Prereq p ON p.CLASE_REL = k.CLASE_REL
                     AND (p.CARRERAS_REL = k.CARRERAS_REL OR p.CARRERAS_REL IS NULL)
  LEFT JOIN #Estado s ON s.EstudianteKey = k.EstudianteKey AND s.CarreraKey = k.CarreraKey AND s.CLASE_REL = p.PRE
  GROUP BY k.EstudianteKey, k.CarreraKey, k.AsignaturaKey;
  CREATE UNIQUE CLUSTERED INDEX IX_Req ON #Req(EstudianteKey, CarreraKey, AsignaturaKey);

  /* Base por relación curricular */
  SELECT k.EstudianteKey, k.CarreraKey, k.PensumKey, k.AsignaturaKey, k.ID_REL, k.CLASE_REL,
         CASE WHEN k.Anio >= 1 AND k.Bloque BETWEEN 1 AND 3 THEN (k.Anio - 1) * 3 + k.Bloque END AS Orden,
         s.NotaEfectivaMax, u.Umbral, ISNULL(u.Origen, 'SIN_CONFIGURACION') AS OrigenUmbral,
         ISNULL(s.Aprobada, 0) AS Aprobada, ISNULL(s.PorReparacion, 0) AS PorReparacion,
         ISNULL(s.Convalidada, 0) AS Convalidada, ISNULL(s.CodigoEspecial, 0) AS CodigoEspecial,
         ISNULL(q.Aplicables, 0) AS Aplicables, ISNULL(q.Generales, 0) AS Generales, ISNULL(q.NoAprobados, 0) AS NoAprobados,
         CAST(CASE WHEN io.ID_REL IS NOT NULL THEN 1 ELSE 0 END AS bit) AS InscritaEnObjetivo
  INTO #Base
  FROM #Curriculo k
  LEFT JOIN #Estado s ON s.EstudianteKey = k.EstudianteKey AND s.CarreraKey = k.CarreraKey AND s.CLASE_REL = k.CLASE_REL
  LEFT JOIN #Umbral u ON u.CarreraKey = k.CarreraKey
  LEFT JOIN #Req q ON q.EstudianteKey = k.EstudianteKey AND q.CarreraKey = k.CarreraKey AND q.AsignaturaKey = k.AsignaturaKey
  LEFT JOIN #InscritasObjetivo io ON io.ID_REL = k.ID_REL AND io.CLASE_REL = k.CLASE_REL;

  /* R6. Progresión y estado final */
  ;WITH B0 AS (
    SELECT b.*, CASE WHEN b.Orden IS NOT NULL THEN ((b.Orden - 1) % 3) + 1 END AS BloqueAsig
    FROM #Base b
  ), P AS (
    SELECT B0.*,
           MIN(CASE WHEN B0.Aprobada = 0 AND B0.Convalidada = 0
                     AND (@AlinearBloqueCiclo < 2 OR B0.BloqueAsig = @Ciclo) THEN B0.Orden END)
             OVER (PARTITION BY B0.EstudianteKey, B0.CarreraKey) AS PrimerOrden
    FROM B0
  ), E AS (
    SELECT P.*,
      CAST(CASE
        WHEN Umbral IS NULL                              THEN 'REVISION_UMBRAL'
        WHEN Orden IS NULL                               THEN 'REVISION_PENSUM'
        WHEN Aprobada = 1                                THEN 'APROBADA'
        WHEN Convalidada = 1                             THEN 'CONVALIDADA'
        WHEN CodigoEspecial = 1                          THEN 'REVISION_CODIGO_NOTA'
        WHEN @AlinearBloqueCiclo > 0 AND BloqueAsig <> @Ciclo THEN 'BLOQUE_NO_OFERTADO'
        WHEN @AlinearBloqueCiclo = 2
             AND Orden >= PrimerOrden + 3 * @BloquesProgresion THEN 'BLOQUE_POSTERIOR'
        WHEN @AlinearBloqueCiclo < 2
             AND Orden >= PrimerOrden + @BloquesProgresion  THEN 'BLOQUE_POSTERIOR'
        WHEN NoAprobados > 0                             THEN 'BLOQUEO_PRERREQUISITO'
        ELSE 'DEMANDA_VERIFICABLE' END AS varchar(40)) AS EstadoRegla
    FROM P
  ), D AS (  /* AC-22: una relación por estudiante y asignatura */
    SELECT E.*, ROW_NUMBER() OVER (PARTITION BY EstudianteKey, AsignaturaKey
             ORDER BY CASE WHEN EstadoRegla = 'DEMANDA_VERIFICABLE' THEN 0 ELSE 1 END, Orden, CarreraKey) AS rn
    FROM E
  )
  SELECT EstudianteKey, CarreraKey, PensumKey, AsignaturaKey, Orden, PrimerOrden,
         NotaEfectivaMax, Umbral, OrigenUmbral, PorReparacion, Convalidada,
         Aplicables, Generales, NoAprobados, EstadoRegla,
         CAST(CASE WHEN EstadoRegla = 'DEMANDA_VERIFICABLE' THEN 1 ELSE 0 END AS bit) AS DemandaVerificable,
         InscritaEnObjetivo, rn
  INTO #Resultado FROM D;
  DECLARE @RelacionesColapsadas int = (SELECT COUNT(*) FROM #Resultado WHERE rn > 1);
  DELETE FROM #Resultado WHERE rn > 1;

  IF @Aplicar = 1
  BEGIN
    BEGIN TRAN;
      DELETE FROM dw.DemandaPotencialV2 WHERE Escenario = @Escenario AND PeriodoKey = @PeriodoKey;
      DELETE FROM dw.AsignacionDemandaV2 WHERE Escenario = @Escenario AND PeriodoKey = @PeriodoKey;
      DELETE FROM dw.EscenarioDemandaV2 WHERE Escenario = @Escenario AND PeriodoKey = @PeriodoKey;
      INSERT dw.EscenarioDemandaV2(Escenario, PeriodoKey, CodigoPeriodo, FechaCorte, Poblacion, PeriodoPoblacionKey,
             BloquesProgresion, Carreras, NotaMinimaPredeterminada, ConvalidacionAprueba, VersionReglas)
      VALUES (@Escenario, @PeriodoKey, @CodigoObjetivo, @FechaCorte, @Poblacion, @PeriodoPoblacionKey,
              @BloquesProgresion, @Carreras, @NotaMinimaPredeterminada, @ConvalidacionAprueba, @Version);
      INSERT dw.DemandaPotencialV2(Escenario, PeriodoKey, EstudianteKey, CarreraKey, PensumKey, AsignaturaKey,
             OrdenCurricular, PrimerOrdenPendiente, NotaEfectivaMaxima, UmbralAplicado, OrigenUmbral,
             AprobadaPorReparacion, Convalidada, PrerequisitosAplicables, PrerequisitosGenerales,
             PrerequisitosNoAprobados, EstadoRegla, DemandaVerificable, InscritaEnObjetivo, TipoPoblacion)
      SELECT @Escenario, @PeriodoKey, r.EstudianteKey, r.CarreraKey, r.PensumKey, r.AsignaturaKey,
             r.Orden, r.PrimerOrden, r.NotaEfectivaMax, r.Umbral, r.OrigenUmbral,
             r.PorReparacion, r.Convalidada, r.Aplicables, r.Generales, r.NoAprobados,
             r.EstadoRegla, r.DemandaVerificable, r.InscritaEnObjetivo, a.Tipo
      FROM #Resultado r
      JOIN dw.DimEstudiante e ON e.EstudianteKey = r.EstudianteKey
      LEFT JOIN #Activos a ON a.ID_REL = e.ID_REL;
    COMMIT;
  END;

  /* ------------------------- Resultados ------------------------------ */
  PRINT '310.A - Parámetros del escenario';
  SELECT @Escenario AS Escenario, @PeriodoKey AS PeriodoKey, @CodigoObjetivo AS PeriodoObjetivo,
         @FechaCorte AS FechaCorte, @EstadoCalendario AS EstadoCalendario, @Poblacion AS Poblacion,
         @CodigoPoblacion AS PeriodoPoblacion, @BloquesProgresion AS BloquesProgresion,
         ISNULL(@Carreras, N'(todas)') AS Carreras, @Version AS VersionReglas, @Aplicar AS Aplicado;

  PRINT '310.F - Población y oferta (D-07)';
  SELECT @Poblacion AS Poblacion, (SELECT COUNT(*) FROM #Activos) AS EstudiantesPoblacion,
         @FiltrarOferta AS FiltroOfertaAplicado,
         CASE WHEN @CarrerasOfertadas = 0 THEN 'SIN_ARANCEL_PERIODO_NO_FILTRADO'
              WHEN @CarrerasOfertadas IS NULL THEN 'NO_SOLICITADO' ELSE 'APLICADO' END AS EstadoFiltroOferta,
         @CarrerasOfertadas AS CarrerasOfertadas, @EstExcluidosOferta AS EstudiantesExcluidosPorOferta,
         (SELECT COUNT(*) FROM #Ids i WHERE NOT EXISTS (SELECT 1 FROM #Historial h WHERE h.ID_REL = i.ID_REL)) AS EstudiantesSinHistorial_NuevoIngreso,
         (SELECT COUNT(*) FROM #Ids i WHERE EXISTS (SELECT 1 FROM #Historial h WHERE h.ID_REL = i.ID_REL)) AS EstudiantesConHistorial_Reingreso,
         (SELECT COUNT(*) FROM #Activos WHERE Tipo = 'MATRICULADO') AS PoblacionMatriculada,
         (SELECT COUNT(*) FROM #Activos WHERE Tipo = 'CONTINUIDAD') AS PoblacionContinuidad,
         @RetiradosExcluidos AS RetiradosOficialesExcluidos, @PeriodosContinuidad AS PeriodosContinuidad,
         @Ciclo AS CicloPeriodo, @AlinearBloqueCiclo AS AlinearBloqueCiclo;

  PRINT '310.B - Resumen de demanda';
  SELECT COUNT(*) AS RelacionesCurriculares,
         COUNT(DISTINCT EstudianteKey) AS EstudiantesCohorte,
         SUM(CONVERT(int, DemandaVerificable)) AS RelacionesDemandaVerificable,
         COUNT(DISTINCT CASE WHEN DemandaVerificable = 1 THEN EstudianteKey END) AS EstudiantesConDemanda,
         COUNT(DISTINCT CASE WHEN DemandaVerificable = 1 THEN AsignaturaKey END) AS AsignaturasConDemanda,
         SUM(CASE WHEN DemandaVerificable = 1 AND InscritaEnObjetivo = 1 THEN 1 ELSE 0 END) AS VerificablesInscritas,
         SUM(CONVERT(int, InscritaEnObjetivo)) AS InscripcionesRealesEnPensum,
         CAST(100.0 * SUM(CASE WHEN DemandaVerificable = 1 AND InscritaEnObjetivo = 1 THEN 1 ELSE 0 END)
              / NULLIF(SUM(CONVERT(int, DemandaVerificable)), 0) AS decimal(6,2)) AS PrecisionPct,
         CAST(100.0 * SUM(CASE WHEN DemandaVerificable = 1 AND InscritaEnObjetivo = 1 THEN 1 ELSE 0 END)
              / NULLIF(SUM(CONVERT(int, InscritaEnObjetivo)), 0) AS decimal(6,2)) AS ExhaustividadPct,
         @RelacionesColapsadas AS RelacionesColapsadasPorDobleCarrera,
         @FichasMultiples AS FichasMultiplesMismaCarrera
  FROM #Resultado;

  PRINT '310.C - Relaciones por estado de regla';
  SELECT EstadoRegla, COUNT(*) AS Relaciones, COUNT(DISTINCT EstudianteKey) AS Estudiantes,
         SUM(CONVERT(int, InscritaEnObjetivo)) AS InscritasEnObjetivo
  FROM #Resultado GROUP BY EstadoRegla ORDER BY Relaciones DESC;

  PRINT '310.D - Efecto de las correcciones de reglas';
  SELECT SUM(CONVERT(int, PorReparacion)) AS AsignaturasAprobadasPorReparacion,
         SUM(CASE WHEN Generales > 0 THEN 1 ELSE 0 END) AS RelacionesConPrerrequisitoGeneral,
         SUM(CASE WHEN OrigenUmbral = 'PREDETERMINADO_CERO' THEN 1 ELSE 0 END) AS RelacionesConUmbralPredeterminado,
         SUM(CASE WHEN OrigenUmbral NOT IN ('CONFIGURADO','PREDETERMINADO_CERO') THEN 1 ELSE 0 END) AS RelacionesSinUmbralValido
  FROM #Resultado;

  PRINT '310.E - Fichas activas excluidas por dimensiones desactualizadas (solo sin filtro de carreras)';
  SELECT * FROM #ExcluidasDimension ORDER BY EstudiantesExcluidos DESC;
END;
GO

/* --------------------- 3. Distribución de cupos --------------------- */
IF OBJECT_ID('etl.usp311_DistribuirDemandaV2','P') IS NULL
  EXEC('CREATE PROCEDURE etl.usp311_DistribuirDemandaV2 AS RETURN 0;');
GO
ALTER PROCEDURE etl.usp311_DistribuirDemandaV2
  @Escenario varchar(40), @PeriodoKey int,
  @MinimoGrupo int = 3, @MaximoGrupo int = 30, @Aplicar bit = 1
AS
BEGIN
  SET NOCOUNT ON; SET XACT_ABORT ON;
  IF @MinimoGrupo < 1 OR @MaximoGrupo < @MinimoGrupo THROW 63201, 'Límites de grupo inválidos.', 1;
  IF NOT EXISTS (SELECT 1 FROM dw.DemandaPotencialV2 WHERE Escenario = @Escenario AND PeriodoKey = @PeriodoKey AND DemandaVerificable = 1)
    THROW 63202, 'No hay demanda verificable para el escenario; ejecute usp310.', 1;

  SELECT d.EstudianteKey, d.CarreraKey, d.AsignaturaKey, d.OrdenCurricular, a.CLASE_REL
  INTO #Dem
  FROM dw.DemandaPotencialV2 d JOIN dw.DimAsignatura a ON a.AsignaturaKey = d.AsignaturaKey
  WHERE d.Escenario = @Escenario AND d.PeriodoKey = @PeriodoKey AND d.DemandaVerificable = 1;

  /* R10. Máximo de asignaturas: ficha (sede 01, turno 5) -> REG_100A -> REG_110A */
  ;WITH Est AS (SELECT DISTINCT EstudianteKey, CarreraKey FROM #Dem),
  Fichas AS (
    SELECT s.EstudianteKey, s.CarreraKey,
           NULLIF(LTRIM(RTRIM(f.ARANCEL_REL)), '') COLLATE DATABASE_DEFAULT AS Arancel,
           cab.ARANCEL_REL AS Cabecera, det.NUM_ASIGNATURAS AS Cantidad
    FROM Est s
    JOIN dw.DimEstudiante e ON e.EstudianteKey = s.EstudianteKey
    JOIN dw.DimCarrera c ON c.CarreraKey = s.CarreraKey
    LEFT JOIN REGISTRO.dbo.REG_010A f
      ON LTRIM(RTRIM(f.ID_REL)) COLLATE DATABASE_DEFAULT = e.ID_REL
     AND LTRIM(RTRIM(f.CARRERAS_REL)) COLLATE DATABASE_DEFAULT = c.CARRERAS_REL
     AND LTRIM(RTRIM(f.SUCURSAL_REL)) = '01' AND TRY_CONVERT(int, f.TURNO_010) = 5
    LEFT JOIN REGISTRO.dbo.REG_100A cab ON cab.ARANCEL_REL = f.ARANCEL_REL
    LEFT JOIN REGISTRO.dbo.REG_110A det ON det.ARANCEL_REL = cab.ARANCEL_REL AND det.CARRERAS_REL = f.CARRERAS_REL
  )
  SELECT EstudianteKey, CarreraKey, MIN(Arancel) AS Arancel,
         CASE WHEN COUNT(Arancel) <> COUNT(*) OR COUNT(DISTINCT Arancel) > 1 OR COUNT(Cabecera) <> COUNT(*)
                OR COUNT(Cantidad) <> COUNT(*) OR MIN(Cantidad) <> MAX(Cantidad)
                OR TRY_CONVERT(int, MIN(Cantidad)) IS NULL OR MIN(Cantidad) < 1 THEN NULL
              ELSE TRY_CONVERT(int, MIN(Cantidad)) END AS Maximo,
         CAST(CASE WHEN COUNT(Arancel) <> COUNT(*) THEN 'FICHA_O_ARANCEL_AUSENTE'
                   WHEN COUNT(DISTINCT Arancel) > 1 THEN 'ARANCELES_DISTINTOS_EN_FICHA'
                   WHEN COUNT(Cabecera) <> COUNT(*) THEN 'ARANCEL_SIN_CABECERA'
                   WHEN COUNT(Cantidad) <> COUNT(*) THEN 'DETALLE_O_CANTIDAD_AUSENTE'
                   WHEN MIN(Cantidad) <> MAX(Cantidad) THEN 'MAXIMOS_CONFLICTIVOS'
                   WHEN TRY_CONVERT(int, MIN(Cantidad)) IS NULL OR MIN(Cantidad) < 1 THEN 'MAXIMO_INVALIDO'
              END AS varchar(40)) AS Incidencia
  INTO #Limites FROM Fichas GROUP BY EstudianteKey, CarreraKey;
  CREATE UNIQUE CLUSTERED INDEX IX_Limites ON #Limites(EstudianteKey, CarreraKey);

  /* AC-21. Priorización por orden curricular; desempate por código */
  SELECT d.EstudianteKey, d.CarreraKey, d.AsignaturaKey, l.Maximo, l.Arancel, l.Incidencia,
         ROW_NUMBER() OVER (PARTITION BY d.EstudianteKey, d.CarreraKey
                            ORDER BY CASE WHEN d.OrdenCurricular IS NULL THEN 1 ELSE 0 END,
                                     d.OrdenCurricular, d.CLASE_REL) AS Prioridad
  INTO #Cand FROM #Dem d JOIN #Limites l ON l.EstudianteKey = d.EstudianteKey AND l.CarreraKey = d.CarreraKey;

  SELECT AsignaturaKey, COUNT(*) AS Total,
         CASE WHEN COUNT(*) < @MinimoGrupo THEN 0 ELSE (COUNT(*) + @MaximoGrupo - 1) / @MaximoGrupo END AS Grupos
  INTO #Dim FROM #Cand WHERE Incidencia IS NULL AND Prioridad <= Maximo
  GROUP BY AsignaturaKey;

  /* Distribución equilibrada; se ordena por carrera para no fragmentarlas */
  ;WITH O AS (
    SELECT c.*, d.Total, d.Grupos,
           ROW_NUMBER() OVER (PARTITION BY c.AsignaturaKey ORDER BY c.CarreraKey, c.EstudianteKey) AS Pos
    FROM #Cand c JOIN #Dim d ON d.AsignaturaKey = c.AsignaturaKey
    WHERE c.Incidencia IS NULL AND c.Prioridad <= c.Maximo
  )
  SELECT EstudianteKey, CarreraKey, AsignaturaKey, Prioridad, Maximo, Arancel, Incidencia,
         CASE WHEN Grupos = 0 THEN NULL ELSE ((Pos - 1) * Grupos / Total) + 1 END AS NumeroGrupo,
         Total, Grupos,
         CAST(CASE WHEN Grupos = 0 THEN 'BAJO_MINIMO' ELSE 'ASIGNADO' END AS varchar(40)) AS EstadoOferta
  INTO #Asig FROM O;
  INSERT #Asig
  SELECT c.EstudianteKey, c.CarreraKey, c.AsignaturaKey, c.Prioridad, c.Maximo, c.Arancel, c.Incidencia,
         NULL, ISNULL(d.Total, 0), ISNULL(d.Grupos, 0),
         CASE WHEN c.Incidencia IS NOT NULL THEN 'SIN_LIMITE_RESUELTO' ELSE 'EXCEDE_MAXIMO_ASIGNATURAS' END
  FROM #Cand c LEFT JOIN #Dim d ON d.AsignaturaKey = c.AsignaturaKey
  WHERE c.Incidencia IS NOT NULL OR c.Prioridad > c.Maximo;

  /* Controles (equivalentes a la auditoría 183, con los mismos parámetros) */
  IF (SELECT COUNT(*) FROM #Asig) <> (SELECT COUNT(*) FROM #Dem)
    THROW 63203, 'La distribución no conserva todas las relaciones de demanda.', 1;
  IF EXISTS (SELECT 1 FROM #Asig GROUP BY EstudianteKey, AsignaturaKey HAVING COUNT(*) > 1)
    THROW 63204, 'Relación estudiante-asignatura duplicada.', 1;
  IF EXISTS (SELECT 1 FROM #Asig WHERE NumeroGrupo IS NOT NULL GROUP BY AsignaturaKey, NumeroGrupo
             HAVING COUNT(*) < @MinimoGrupo OR COUNT(*) > @MaximoGrupo)
    THROW 63205, 'Grupo fuera de los límites de capacidad.', 1;

  IF @Aplicar = 1
  BEGIN
    BEGIN TRAN;
      DELETE FROM dw.AsignacionDemandaV2 WHERE Escenario = @Escenario AND PeriodoKey = @PeriodoKey;
      INSERT dw.AsignacionDemandaV2(Escenario, PeriodoKey, EstudianteKey, CarreraKey, AsignaturaKey, Prioridad,
             MaximoAsignaturas, ArancelFicha, IncidenciaLimite, NumeroGrupo, TotalDemandaAsignatura,
             GruposAsignatura, CuposGrupo, EstadoOferta)
      SELECT @Escenario, @PeriodoKey, EstudianteKey, CarreraKey, AsignaturaKey, Prioridad, Maximo, Arancel,
             Incidencia, NumeroGrupo, Total, Grupos,
             CASE WHEN NumeroGrupo IS NULL THEN NULL ELSE COUNT(*) OVER (PARTITION BY AsignaturaKey, NumeroGrupo) END,
             EstadoOferta
      FROM #Asig;
      UPDATE dw.EscenarioDemandaV2 SET MinimoGrupo = @MinimoGrupo, MaximoGrupo = @MaximoGrupo
      WHERE Escenario = @Escenario AND PeriodoKey = @PeriodoKey;
    COMMIT;
  END;

  PRINT '311.A - Resumen de planificación';
  ;WITH G AS (
    SELECT AsignaturaKey, NumeroGrupo, COUNT(DISTINCT CarreraKey) AS Carreras
    FROM #Asig WHERE NumeroGrupo IS NOT NULL GROUP BY AsignaturaKey, NumeroGrupo
  )
  SELECT COUNT(*) AS RelacionesDemanda, COUNT(DISTINCT EstudianteKey) AS Estudiantes,
         COUNT(DISTINCT AsignaturaKey) AS Asignaturas,
         SUM(CASE WHEN EstadoOferta = 'ASIGNADO' THEN 1 ELSE 0 END) AS CuposAsignados,
         SUM(CASE WHEN EstadoOferta = 'BAJO_MINIMO' THEN 1 ELSE 0 END) AS BajoMinimo,
         SUM(CASE WHEN EstadoOferta = 'EXCEDE_MAXIMO_ASIGNATURAS' THEN 1 ELSE 0 END) AS FueraDeCarga,
         SUM(CASE WHEN EstadoOferta = 'SIN_LIMITE_RESUELTO' THEN 1 ELSE 0 END) AS SinLimiteResuelto,
         (SELECT COUNT(*) FROM G) AS GruposPropuestos,
         (SELECT COUNT(*) FROM G WHERE Carreras > 1) AS GruposCompartidos,
         (SELECT COUNT(*) FROM #Dim WHERE Grupos = 0) AS AsignaturasBajoMinimo,
         @MinimoGrupo AS MinimoGrupo, @MaximoGrupo AS MaximoGrupo
  FROM #Asig;

  PRINT '311.B - Máximos de carga aplicados e incidencias';
  SELECT ISNULL(CONVERT(varchar(10), Maximo), 'NULL') AS MaximoAsignaturas, ISNULL(Incidencia, 'OK') AS Incidencia,
         COUNT(*) AS EstudiantesCarrera
  FROM #Limites GROUP BY Maximo, Incidencia ORDER BY Maximo;

  PRINT '311.C - Casos de exceso de carga (evidencia AC-20 / AC-21; muestra de 20)';
  SELECT TOP (20) c.EstudianteKey, c.CarreraKey, COUNT(*) AS Candidaturas, MAX(c.Maximo) AS Maximo,
         SUM(CASE WHEN c.Prioridad <= c.Maximo THEN 1 ELSE 0 END) AS Seleccionadas,
         SUM(CASE WHEN c.Prioridad > c.Maximo THEN 1 ELSE 0 END) AS Excluidas
  FROM #Cand c WHERE c.Incidencia IS NULL
  GROUP BY c.EstudianteKey, c.CarreraKey HAVING COUNT(*) > MAX(c.Maximo)
  ORDER BY Candidaturas DESC;
END;
GO

/* ------------- 4. Comparación v1 (181/182) frente a v2 -------------- */
IF OBJECT_ID('etl.usp312_CompararV1V2','P') IS NULL
  EXEC('CREATE PROCEDURE etl.usp312_CompararV1V2 AS RETURN 0;');
GO
ALTER PROCEDURE etl.usp312_CompararV1V2
  @Escenario varchar(40), @PeriodoKey int
AS
BEGIN
  SET NOCOUNT ON;
  SELECT EstudianteKey, AsignaturaKey INTO #V1
  FROM dw.HechoDemandaPotencial181 WHERE PeriodoKey = @PeriodoKey AND DemandaPotencialVerificable = 1;
  SELECT EstudianteKey, AsignaturaKey, CarreraKey INTO #Alcance
  FROM dw.DemandaPotencialV2 WHERE Escenario = @Escenario AND PeriodoKey = @PeriodoKey;
  /* Si el escenario usa muestra de carreras, v1 se restringe a la misma cohorte */
  DELETE v FROM #V1 v WHERE NOT EXISTS (SELECT 1 FROM #Alcance a WHERE a.EstudianteKey = v.EstudianteKey);
  SELECT EstudianteKey, AsignaturaKey INTO #V2
  FROM dw.DemandaPotencialV2 WHERE Escenario = @Escenario AND PeriodoKey = @PeriodoKey AND DemandaVerificable = 1;

  PRINT '312.A - Coincidencia de conjuntos (misma cohorte)';
  SELECT (SELECT COUNT(*) FROM #V1) AS RelacionesV1, (SELECT COUNT(*) FROM #V2) AS RelacionesV2,
         (SELECT COUNT(*) FROM #V1 a JOIN #V2 b ON b.EstudianteKey = a.EstudianteKey AND b.AsignaturaKey = a.AsignaturaKey) AS EnAmbas,
         (SELECT COUNT(*) FROM (SELECT * FROM #V1 EXCEPT SELECT * FROM #V2) x) AS SoloV1,
         (SELECT COUNT(*) FROM (SELECT * FROM #V2 EXCEPT SELECT * FROM #V1) x) AS SoloV2;

  PRINT '312.B - Relaciones que v2 deja de considerar, según la regla v2 que las excluye';
  SELECT ISNULL(d.EstadoRegla, 'FUERA_DE_COHORTE_V2') AS MotivoV2, COUNT(*) AS Relaciones
  FROM (SELECT * FROM #V1 EXCEPT SELECT * FROM #V2) x
  LEFT JOIN dw.DemandaPotencialV2 d ON d.Escenario = @Escenario AND d.PeriodoKey = @PeriodoKey
   AND d.EstudianteKey = x.EstudianteKey AND d.AsignaturaKey = x.AsignaturaKey
  GROUP BY d.EstadoRegla ORDER BY Relaciones DESC;

  PRINT '312.C - Relaciones nuevas en v2, según el estado que tenían en v1';
  SELECT ISNULL(h.EstadoEvaluacion, 'FUERA_DE_COHORTE_V1') AS EstadoV1, COUNT(*) AS Relaciones,
         SUM(CONVERT(int, d.AprobadaPorReparacion)) AS ConReparacionInvolucrada,
         SUM(CASE WHEN d.PrerequisitosGenerales > 0 THEN 1 ELSE 0 END) AS ConPrerrequisitoGeneral
  FROM (SELECT * FROM #V2 EXCEPT SELECT * FROM #V1) x
  JOIN dw.DemandaPotencialV2 d ON d.Escenario = @Escenario AND d.PeriodoKey = @PeriodoKey
   AND d.EstudianteKey = x.EstudianteKey AND d.AsignaturaKey = x.AsignaturaKey
  LEFT JOIN dw.ConciliacionAcademica180 h ON h.PeriodoKey = @PeriodoKey
   AND h.EstudianteKey = x.EstudianteKey AND h.AsignaturaKey = x.AsignaturaKey
  GROUP BY h.EstadoEvaluacion ORDER BY Relaciones DESC;
END;
GO

/* ------------------- 5. Vistas para Superset y tesis ------------------ */
IF OBJECT_ID('bi.vw311_PlanificacionEscenarioAsignatura','V') IS NULL
  EXEC('CREATE VIEW bi.vw311_PlanificacionEscenarioAsignatura AS SELECT 1 AS x;');
GO
ALTER VIEW bi.vw311_PlanificacionEscenarioAsignatura
AS
SELECT d.Escenario, d.PeriodoKey, s.CodigoPeriodo, s.FechaCorte,
       a.CLASE_REL AS CodigoAsignatura, a.NombreAsignatura,
       COUNT(*) AS DemandaVerificable,
       COUNT(DISTINCT d.CarreraKey) AS CarrerasConDemanda,
       SUM(CASE WHEN x.EstadoOferta = 'ASIGNADO' THEN 1 ELSE 0 END) AS CuposAsignados,
       SUM(CASE WHEN x.EstadoOferta = 'BAJO_MINIMO' THEN 1 ELSE 0 END) AS DemandaBajoMinimo,
       SUM(CASE WHEN x.EstadoOferta = 'EXCEDE_MAXIMO_ASIGNATURAS' THEN 1 ELSE 0 END) AS DemandaFueraDeCarga,
       SUM(CASE WHEN x.EstadoOferta = 'SIN_LIMITE_RESUELTO' THEN 1 ELSE 0 END) AS DemandaSinLimiteResuelto,
       MAX(x.GruposAsignatura) AS GruposPropuestos,
       SUM(CONVERT(int, d.InscritaEnObjetivo)) AS InscritasRealesEnObjetivo
FROM dw.DemandaPotencialV2 d
JOIN dw.EscenarioDemandaV2 s ON s.Escenario = d.Escenario AND s.PeriodoKey = d.PeriodoKey
JOIN dw.DimAsignatura a ON a.AsignaturaKey = d.AsignaturaKey
LEFT JOIN dw.AsignacionDemandaV2 x ON x.Escenario = d.Escenario AND x.PeriodoKey = d.PeriodoKey
 AND x.EstudianteKey = d.EstudianteKey AND x.AsignaturaKey = d.AsignaturaKey
WHERE d.DemandaVerificable = 1
GROUP BY d.Escenario, d.PeriodoKey, s.CodigoPeriodo, s.FechaCorte, a.CLASE_REL, a.NombreAsignatura;
GO
IF OBJECT_ID('bi.vw311_ResumenEscenario','V') IS NULL
  EXEC('CREATE VIEW bi.vw311_ResumenEscenario AS SELECT 1 AS x;');
GO
ALTER VIEW bi.vw311_ResumenEscenario
AS
SELECT s.Escenario, s.PeriodoKey, s.CodigoPeriodo, s.FechaCorte, s.Poblacion, s.BloquesProgresion,
       s.Carreras, s.VersionReglas, s.MinimoGrupo, s.MaximoGrupo,
       r.EstudiantesCohorte, r.RelacionesVerificables, r.EstudiantesConDemanda, r.VerificablesInscritas,
       r.InscripcionesRealesEnPensum,
       CAST(100.0 * r.VerificablesInscritas / NULLIF(r.RelacionesVerificables, 0) AS decimal(6,2)) AS PrecisionPct,
       CAST(100.0 * r.VerificablesInscritas / NULLIF(r.InscripcionesRealesEnPensum, 0) AS decimal(6,2)) AS ExhaustividadPct,
       g.CuposAsignados, g.BajoMinimo, g.FueraDeCarga, g.GruposPropuestos
FROM dw.EscenarioDemandaV2 s
CROSS APPLY (
  SELECT COUNT(DISTINCT d.EstudianteKey) AS EstudiantesCohorte,
         SUM(CONVERT(int, d.DemandaVerificable)) AS RelacionesVerificables,
         COUNT(DISTINCT CASE WHEN d.DemandaVerificable = 1 THEN d.EstudianteKey END) AS EstudiantesConDemanda,
         SUM(CASE WHEN d.DemandaVerificable = 1 AND d.InscritaEnObjetivo = 1 THEN 1 ELSE 0 END) AS VerificablesInscritas,
         SUM(CONVERT(int, d.InscritaEnObjetivo)) AS InscripcionesRealesEnPensum
  FROM dw.DemandaPotencialV2 d WHERE d.Escenario = s.Escenario AND d.PeriodoKey = s.PeriodoKey
) r
OUTER APPLY (
  SELECT SUM(CASE WHEN x.EstadoOferta = 'ASIGNADO' THEN 1 ELSE 0 END) AS CuposAsignados,
         SUM(CASE WHEN x.EstadoOferta = 'BAJO_MINIMO' THEN 1 ELSE 0 END) AS BajoMinimo,
         SUM(CASE WHEN x.EstadoOferta = 'EXCEDE_MAXIMO_ASIGNATURAS' THEN 1 ELSE 0 END) AS FueraDeCarga,
         COUNT(DISTINCT CASE WHEN x.NumeroGrupo IS NOT NULL
               THEN CONVERT(varchar(12), x.AsignaturaKey) + '-' + CONVERT(varchar(6), x.NumeroGrupo) END) AS GruposPropuestos
  FROM dw.AsignacionDemandaV2 x WHERE x.Escenario = s.Escenario AND x.PeriodoKey = s.PeriodoKey
) g;
GO
