/* =====================================================================
   110_Carga_Dimensiones.sql   (versión 110.v1, 03/12/2026; origen: 350)
   Carga incremental de las dimensiones desde SIAGES (base REGISTRO):
   DimCarrera, DimEstudiante, DimPensum y DimAsignatura (sede 01,
   turno diurno 5). Solo INSERTA claves nuevas; no actualiza ni elimina.
   Se ejecuta antes de cada cálculo (antes de etl/500_Orquestacion_Calculo).
   SIAGES solo se lee. SQL Server 2016 (nivel 130).
   ===================================================================== */
USE DM_DemandaAcademica;
SET NOCOUNT ON;
GO
PRINT '110.A - Objetos requeridos (todos deben existir)';
SELECT v.Objeto, CASE WHEN OBJECT_ID(v.Objeto) IS NULL THEN 'FALTA' ELSE 'OK' END AS Estado
FROM (VALUES ('dw.DimCarrera'),('dw.DimEstudiante'),('dw.DimPensum'),('dw.DimAsignatura'),('dw.DimPeriodo'),
             ('dw.MatriculaHistorica189')) v(Objeto);
GO

/* ------------------- PARTE B: carga incremental ---------------------
   Inserta solo lo que falta. Los nombres descriptivos quedan NULL
   cuando no existe una fuente confirmada para ellos.                 */
USE DM_DemandaAcademica;
SET NOCOUNT ON; SET XACT_ABORT ON;
DECLARE @Antes TABLE(Tabla sysname, Filas int);
INSERT @Antes SELECT 'DimCarrera', COUNT(*) FROM dw.DimCarrera UNION ALL
              SELECT 'DimEstudiante', COUNT(*) FROM dw.DimEstudiante UNION ALL
              SELECT 'DimPensum', COUNT(*) FROM dw.DimPensum UNION ALL
              SELECT 'DimAsignatura', COUNT(*) FROM dw.DimAsignatura;
BEGIN TRAN;
  INSERT dw.DimCarrera(CARRERAS_REL)
  SELECT DISTINCT LTRIM(RTRIM(r.CARRERAS_REL)) COLLATE DATABASE_DEFAULT
  FROM REGISTRO.dbo.REG_010A r
  WHERE LTRIM(RTRIM(r.SUCURSAL_REL)) = '01' AND TRY_CONVERT(int, r.TURNO_010) = 5
    AND NULLIF(LTRIM(RTRIM(r.CARRERAS_REL)), '') IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM dw.DimCarrera c WHERE c.CARRERAS_REL = LTRIM(RTRIM(r.CARRERAS_REL)) COLLATE DATABASE_DEFAULT);

  INSERT dw.DimEstudiante(ID_REL)
  SELECT DISTINCT LTRIM(RTRIM(r.ID_REL)) COLLATE DATABASE_DEFAULT
  FROM REGISTRO.dbo.REG_010A r
  WHERE LTRIM(RTRIM(r.SUCURSAL_REL)) = '01' AND TRY_CONVERT(int, r.TURNO_010) = 5
    AND NULLIF(LTRIM(RTRIM(r.ID_REL)), '') IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM dw.DimEstudiante e WHERE e.ID_REL = LTRIM(RTRIM(r.ID_REL)) COLLATE DATABASE_DEFAULT);

  INSERT dw.DimPensum(PENSUM_REL, CarreraKey)
  SELECT DISTINCT LTRIM(RTRIM(r.PENSUM_REL)) COLLATE DATABASE_DEFAULT, c.CarreraKey
  FROM REGISTRO.dbo.REG_010A r
  JOIN dw.DimCarrera c ON c.CARRERAS_REL = LTRIM(RTRIM(r.CARRERAS_REL)) COLLATE DATABASE_DEFAULT
  WHERE LTRIM(RTRIM(r.SUCURSAL_REL)) = '01' AND TRY_CONVERT(int, r.TURNO_010) = 5
    AND NULLIF(LTRIM(RTRIM(r.PENSUM_REL)), '') IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM dw.DimPensum p WHERE p.PENSUM_REL = LTRIM(RTRIM(r.PENSUM_REL)) COLLATE DATABASE_DEFAULT);

  INSERT dw.DimAsignatura(CLASE_REL)
  SELECT DISTINCT LTRIM(RTRIM(d.CLASE_REL)) COLLATE DATABASE_DEFAULT
  FROM REGISTRO.dbo.DETALLE_PENSUM d
  WHERE NULLIF(LTRIM(RTRIM(d.CLASE_REL)), '') IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM dw.DimAsignatura a WHERE a.CLASE_REL = LTRIM(RTRIM(d.CLASE_REL)) COLLATE DATABASE_DEFAULT);
COMMIT;

PRINT '110.B - Resultado de la carga incremental';
SELECT a.Tabla, a.Filas AS FilasAntes, d.Filas AS FilasDespues, d.Filas - a.Filas AS Insertadas
FROM @Antes a
JOIN (SELECT 'DimCarrera' AS Tabla, COUNT(*) AS Filas FROM dw.DimCarrera UNION ALL
      SELECT 'DimEstudiante', COUNT(*) FROM dw.DimEstudiante UNION ALL
      SELECT 'DimPensum', COUNT(*) FROM dw.DimPensum UNION ALL
      SELECT 'DimAsignatura', COUNT(*) FROM dw.DimAsignatura) d ON d.Tabla = a.Tabla;
GO
