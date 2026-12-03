/* =====================================================================
   100_Estructura_Base.sql   (versión 100.v1, 03/12/2026)
   Proyecto: Data Mart para la estimación de demanda académica y
   planificación de grupos y cupos, turno diurno, UCC Sede Managua.

   Crea, si no existen, los objetos base sobre los que trabajan los
   módulos 310, 320 y 322:
     - Esquemas dw, etl y bi.
     - Dimensiones: DimPeriodo, DimCarrera, DimEstudiante, DimPensum,
       DimAsignatura.
     - Tabla de matrícula histórica consolidada (dw.MatriculaHistorica189)
       y su vista bi.vw189_MatriculaHistoricaPorAsignatura.
       El procedimiento de carga está en etl/120_Matricula_Historica.sql.
     - Bitácora de procesos: etl.BitacoraProceso.
   Definiciones tomadas del script del servidor institucional
   (24/11/2026). Es idempotente: no modifica objetos existentes.
   SIAGES (base REGISTRO) solo se lee.
   Requisito: la base DM_DemandaAcademica creada, nivel de
   compatibilidad 130 (SQL Server 2016).
   Nota: dw.DimPeriodo se cargó inicialmente con el catálogo de períodos
   de SIAGES (código, fechas de inicio y fin); ver README.
   ===================================================================== */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
USE DM_DemandaAcademica;
GO
IF SCHEMA_ID('dw')  IS NULL EXEC('CREATE SCHEMA dw');
IF SCHEMA_ID('etl') IS NULL EXEC('CREATE SCHEMA etl');
IF SCHEMA_ID('bi')  IS NULL EXEC('CREATE SCHEMA bi');
GO

/* dw.DimPeriodo */
IF OBJECT_ID('dw.DimPeriodo','U') IS NULL
BEGIN
CREATE TABLE [dw].[DimPeriodo](
	[PeriodoKey] [int] IDENTITY(1,1) NOT NULL,
	[PERIODO_REL] [nvarchar](50) NOT NULL,
	[AnioLectivo] [nvarchar](10) NULL,
	[FechaInicio] [date] NULL,
	[FechaFin] [date] NULL,
	[Turno] [nvarchar](50) NULL,
	[Bloque] [nvarchar](30) NULL,
 CONSTRAINT [PK_DimPeriodo] PRIMARY KEY CLUSTERED 
(
	[PeriodoKey] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY],
 CONSTRAINT [UQ_DimPeriodo_PERIODO_REL] UNIQUE NONCLUSTERED 
(
	[PERIODO_REL] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY]
) ON [PRIMARY]
END;
GO

/* dw.DimCarrera */
IF OBJECT_ID('dw.DimCarrera','U') IS NULL
BEGIN
CREATE TABLE [dw].[DimCarrera](
	[CarreraKey] [int] IDENTITY(1,1) NOT NULL,
	[CARRERAS_REL] [nvarchar](50) NOT NULL,
	[NombreCarrera] [nvarchar](200) NULL,
	[Facultad] [nvarchar](150) NULL,
 CONSTRAINT [PK_DimCarrera] PRIMARY KEY CLUSTERED 
(
	[CarreraKey] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY],
 CONSTRAINT [UQ_DimCarrera_CARRERAS_REL] UNIQUE NONCLUSTERED 
(
	[CARRERAS_REL] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY]
) ON [PRIMARY]
END;
GO

/* dw.DimEstudiante */
IF OBJECT_ID('dw.DimEstudiante','U') IS NULL
BEGIN
CREATE TABLE [dw].[DimEstudiante](
	[EstudianteKey] [int] IDENTITY(1,1) NOT NULL,
	[ID_REL] [nvarchar](50) NOT NULL,
 CONSTRAINT [PK_DimEstudiante] PRIMARY KEY CLUSTERED 
(
	[EstudianteKey] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY],
 CONSTRAINT [UQ_DimEstudiante_ID_REL] UNIQUE NONCLUSTERED 
(
	[ID_REL] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY]
) ON [PRIMARY]
END;
GO

/* dw.DimPensum */
IF OBJECT_ID('dw.DimPensum','U') IS NULL
BEGIN
CREATE TABLE [dw].[DimPensum](
	[PensumKey] [int] IDENTITY(1,1) NOT NULL,
	[PENSUM_REL] [nvarchar](50) NOT NULL,
	[CarreraKey] [int] NOT NULL,
 CONSTRAINT [PK_DimPensum] PRIMARY KEY CLUSTERED 
(
	[PensumKey] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY],
 CONSTRAINT [UQ_DimPensum_PENSUM_REL] UNIQUE NONCLUSTERED 
(
	[PENSUM_REL] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY]
) ON [PRIMARY]
END;
GO

/* dw.DimAsignatura */
IF OBJECT_ID('dw.DimAsignatura','U') IS NULL
BEGIN
CREATE TABLE [dw].[DimAsignatura](
	[AsignaturaKey] [int] IDENTITY(1,1) NOT NULL,
	[CLASE_REL] [nvarchar](50) NOT NULL,
	[NombreAsignatura] [nvarchar](200) NULL,
 CONSTRAINT [PK_DimAsignatura] PRIMARY KEY CLUSTERED 
(
	[AsignaturaKey] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY],
 CONSTRAINT [UQ_DimAsignatura_CLASE_REL] UNIQUE NONCLUSTERED 
(
	[CLASE_REL] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY]
) ON [PRIMARY]
END;
GO

/* dw.MatriculaHistorica189 */
IF OBJECT_ID('dw.MatriculaHistorica189','U') IS NULL
BEGIN
CREATE TABLE [dw].[MatriculaHistorica189](
	[PeriodoKey] [int] NOT NULL,
	[EstudianteId] [varchar](11) NOT NULL,
	[AsignaturaKey] [int] NOT NULL,
	[CarreraKey] [int] NULL,
	[FuentePrincipal] [varchar](12) NOT NULL,
	[TieneHistorico] [bit] NOT NULL,
	[TieneInscripcionActual] [bit] NOT NULL,
	[FechaCarga] [datetime2](0) NOT NULL,
 CONSTRAINT [PK_MH189] PRIMARY KEY CLUSTERED 
(
	[PeriodoKey] ASC,
	[EstudianteId] ASC,
	[AsignaturaKey] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY]
) ON [PRIMARY]
END;
GO

/* etl.BitacoraProceso */
IF OBJECT_ID('etl.BitacoraProceso','U') IS NULL
BEGIN
CREATE TABLE [etl].[BitacoraProceso](
	[BitacoraKey] [bigint] IDENTITY(1,1) NOT NULL,
	[EjecucionKey] [int] NULL,
	[NombreProceso] [nvarchar](120) NOT NULL,
	[FechaInicio] [datetime2](0) NOT NULL,
	[FechaFin] [datetime2](0) NULL,
	[Estado] [nvarchar](20) NOT NULL,
	[FilasLeidas] [bigint] NULL,
	[FilasInsertadas] [bigint] NULL,
	[FilasRechazadas] [bigint] NULL,
	[Mensaje] [nvarchar](2000) NULL,
 CONSTRAINT [PK_BitacoraProceso] PRIMARY KEY CLUSTERED 
(
	[BitacoraKey] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY]
) ON [PRIMARY]
END;
GO

/* Restricciones (valores por omisión, claves foráneas y validaciones) */
IF OBJECT_ID('dw.DF_MH189_Fecha') IS NULL
  ALTER TABLE [dw].[MatriculaHistorica189] ADD  CONSTRAINT [DF_MH189_Fecha]  DEFAULT (sysutcdatetime()) FOR [FechaCarga];
IF OBJECT_ID('etl.DF_Bitacora_FechaInicio') IS NULL
  ALTER TABLE [etl].[BitacoraProceso] ADD  CONSTRAINT [DF_Bitacora_FechaInicio]  DEFAULT (sysdatetime()) FOR [FechaInicio];
IF OBJECT_ID('dw.FK_DimPensum_DimCarrera') IS NULL
  ALTER TABLE [dw].[DimPensum]  WITH CHECK ADD  CONSTRAINT [FK_DimPensum_DimCarrera] FOREIGN KEY([CarreraKey])
  REFERENCES [dw].[DimCarrera] ([CarreraKey]);
IF OBJECT_ID('dw.CK_DimPeriodo_Fechas') IS NULL
  ALTER TABLE [dw].[DimPeriodo]  WITH CHECK ADD  CONSTRAINT [CK_DimPeriodo_Fechas] CHECK  (([FechaInicio] IS NULL OR [FechaFin] IS NULL OR [FechaFin]>=[FechaInicio]));
IF OBJECT_ID('etl.CK_Bitacora_Estado') IS NULL
  ALTER TABLE [etl].[BitacoraProceso]  WITH CHECK ADD  CONSTRAINT [CK_Bitacora_Estado] CHECK  (([Estado]=N'ERROR' OR [Estado]=N'COMPLETADO' OR [Estado]=N'INICIADO'));
IF OBJECT_ID('etl.CK_Bitacora_Fechas') IS NULL
  ALTER TABLE [etl].[BitacoraProceso]  WITH CHECK ADD  CONSTRAINT [CK_Bitacora_Fechas] CHECK  (([FechaFin] IS NULL OR [FechaFin]>=[FechaInicio]));
GO

IF OBJECT_ID('bi.vw189_MatriculaHistoricaPorAsignatura','V') IS NULL
  EXEC('CREATE VIEW bi.vw189_MatriculaHistoricaPorAsignatura AS SELECT 1 AS x;');
GO
ALTER VIEW [bi].[vw189_MatriculaHistoricaPorAsignatura]
AS
SELECT m.PeriodoKey,p.PERIODO_REL,p.FechaInicio,p.FechaFin,
       m.AsignaturaKey,a.CLASE_REL AS CodigoAsignatura,a.NombreAsignatura,
       COUNT_BIG(*) AS MatriculaReal,
       COUNT(DISTINCT m.EstudianteId) AS EstudiantesDistintos
FROM dw.MatriculaHistorica189 m
JOIN dw.DimPeriodo p ON p.PeriodoKey=m.PeriodoKey
JOIN dw.DimAsignatura a ON a.AsignaturaKey=m.AsignaturaKey
GROUP BY m.PeriodoKey,p.PERIODO_REL,p.FechaInicio,p.FechaFin,
         m.AsignaturaKey,a.CLASE_REL,a.NombreAsignatura;
GO
