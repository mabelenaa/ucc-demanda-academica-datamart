/* =====================================================================
   500_Orquestacion_Calculo.sql   (versión 500.v1, 03/12/2026)
   Proyecto: Data Mart para la estimación de demanda académica y
   planificación de grupos y cupos, turno diurno, UCC Sede Managua.

   Ejecuta de principio a fin el cálculo vigente y deja en el Data Mart
   los resultados presentados en la tesis. Reemplaza, en un solo script,
   a las ejecuciones 343 (demanda potencial histórica), 322-T2 (plan del
   período siguiente), 351-P1 (piloto) y 324 (planificación vigente).

   ORDEN
     1. Carga incremental de dimensiones          (ejecutar antes 110)
     2. Matrícula histórica consolidada           etl.usp189
     3. Pronósticos de referencia                 etl.usp320 (REF_GLOBAL)
     4. Demanda potencial histórica               etl.usp310 + usp311 (HIST_FINAL)
     5. Demanda potencial del período a planificar etl.usp310 + usp311 (PLAN_FINAL)
     6. Demanda potencial del piloto              etl.usp310 + usp311 (PILOTO_LOCAL_EXANTE)
     7. Planificación en dos capas                etl.usp322 (HIBRIDO_BRECHA, equivalencias 2)
     8. Controles

   CONFIGURACIÓN VIGENTE (decisiones D-07 a D-15)
     Demanda potencial: @Poblacion = 'AUTO', @BloquesProgresion = 1,
                        @AlinearBloqueCiclo = 2 (reglas 310.v5).
     Proyectada:        ingenuo estacional con tendencia (1 año).
     Planificar:        HIBRIDO_BRECHA con @UsarEquivalencias = 2;
                        mínimo de apertura 3, capacidad 30.

   Requisitos: database/100, etl/110 y 120, models/310_v5, 320 y 322_v3 instalados.
   SIAGES (REGISTRO) solo se lee. Idempotente: cada procedimiento
   reemplaza únicamente su escenario y período.
   SQL Server 2016 (nivel 130).
   ===================================================================== */
USE DM_DemandaAcademica;
SET NOCOUNT ON;
GO

/* ------------------------- Parámetros -------------------------------
   Valores de la tesis: validación 2024-IC a 2026-IIC (claves 37 a 47) y
   planificación de 2026-IIIC (clave 48). Para un nuevo ciclo, actualice
   @PeriodoPlan y agregue el período cerrado a #Hist.                 */
IF OBJECT_ID('tempdb..#Param') IS NOT NULL DROP TABLE #Param;
CREATE TABLE #Param(PeriodoPlan int NOT NULL, CarrerasPiloto nvarchar(100) NULL, PeriodosRef int NOT NULL);
INSERT #Param VALUES (48, N'09,08,45', 9);

IF OBJECT_ID('tempdb..#Hist') IS NOT NULL DROP TABLE #Hist;
CREATE TABLE #Hist(PeriodoKey int PRIMARY KEY);
INSERT #Hist VALUES (37),(38),(39),(41),(42),(43),(46),(47);
GO

/* 2. Matrícula histórica consolidada */
PRINT '500.2 - Matrícula histórica';
EXEC etl.usp189_CargarMatriculaHistorica;
GO

/* 3. Pronósticos de referencia (evaluación fuera de muestra) */
PRINT '500.3 - Pronósticos de referencia';
DECLARE @N int = (SELECT PeriodosRef FROM #Param);
EXEC etl.usp320_EvaluarPronosticosReferencia @Escenario = 'REF_GLOBAL', @PeriodosEvaluados = @N;
GO

/* 4-6. Demanda potencial: histórica, período a planificar y piloto */
PRINT '500.4 - Demanda potencial por escenario y período';
IF OBJECT_ID('tempdb..#Corridas') IS NOT NULL DROP TABLE #Corridas;
CREATE TABLE #Corridas(Orden int IDENTITY, Escenario varchar(40), PeriodoKey int, Carreras nvarchar(100) NULL);
INSERT #Corridas(Escenario, PeriodoKey, Carreras)
SELECT 'HIST_FINAL', PeriodoKey, NULL FROM #Hist
UNION ALL SELECT 'HIST_FINAL', PeriodoPlan, NULL FROM #Param
UNION ALL SELECT 'PLAN_FINAL', PeriodoPlan, NULL FROM #Param
UNION ALL SELECT 'PILOTO_LOCAL_EXANTE', PeriodoPlan, CarrerasPiloto FROM #Param WHERE CarrerasPiloto IS NOT NULL;

IF OBJECT_ID('tempdb..#Bitacora') IS NOT NULL DROP TABLE #Bitacora;
CREATE TABLE #Bitacora(Paso varchar(20), Escenario varchar(40), PeriodoKey int, Resultado varchar(10), Mensaje nvarchar(2000));

DECLARE @E varchar(40), @P int, @C nvarchar(100);
DECLARE cur CURSOR LOCAL FAST_FORWARD FOR SELECT Escenario, PeriodoKey, Carreras FROM #Corridas ORDER BY Orden;
OPEN cur; FETCH NEXT FROM cur INTO @E, @P, @C;
WHILE @@FETCH_STATUS = 0
BEGIN
  BEGIN TRY
    EXEC etl.usp310_CalcularDemandaPotencialV2 @Escenario = @E, @PeriodoKey = @P, @Carreras = @C,
         @Poblacion = 'AUTO', @BloquesProgresion = 1, @AlinearBloqueCiclo = 2;
    EXEC etl.usp311_DistribuirDemandaV2 @Escenario = @E, @PeriodoKey = @P, @MinimoGrupo = 3, @MaximoGrupo = 30;
    INSERT #Bitacora VALUES ('POTENCIAL', @E, @P, 'OK', NULL);
  END TRY
  BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    INSERT #Bitacora VALUES ('POTENCIAL', @E, @P, 'ERROR', ERROR_MESSAGE());
  END CATCH;
  FETCH NEXT FROM cur INTO @E, @P, @C;
END;
CLOSE cur; DEALLOCATE cur;

/* 7. Planificación en dos capas (configuración vigente D-11) */
PRINT '500.7 - Planificación en dos capas';
DECLARE cur2 CURSOR LOCAL FAST_FORWARD FOR
  SELECT Escenario, PeriodoKey, Carreras FROM #Corridas
  WHERE NOT (Escenario = 'HIST_FINAL' AND PeriodoKey = (SELECT PeriodoPlan FROM #Param))
  ORDER BY Orden;
OPEN cur2; FETCH NEXT FROM cur2 INTO @E, @P, @C;
WHILE @@FETCH_STATUS = 0
BEGIN
  BEGIN TRY
    EXEC etl.usp322_PlanificarDosCapas @Escenario = @E, @PeriodoKey = @P, @Carreras = @C,
         @Metodo = 'HIBRIDO_BRECHA', @UsarEquivalencias = 2, @MinimoGrupo = 3, @MaximoGrupo = 30,
         @MostrarResultados = 0, @Aplicar = 1;
    INSERT #Bitacora VALUES ('PLANIFICACION', @E, @P, 'OK', NULL);
  END TRY
  BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK;
    INSERT #Bitacora VALUES ('PLANIFICACION', @E, @P, 'ERROR', ERROR_MESSAGE());
  END CATCH;
  FETCH NEXT FROM cur2 INTO @E, @P, @C;
END;
CLOSE cur2; DEALLOCATE cur2;

PRINT '500.8a - Bitácora de la ejecución (todas las filas deben decir OK)';
SELECT * FROM #Bitacora ORDER BY Paso DESC, Escenario, PeriodoKey;
GO

/* 8. Controles */
PRINT '500.8b - Demanda potencial: precisión y exhaustividad por período';
SELECT Escenario, PeriodoKey, CodigoPeriodo, FechaCorte, Poblacion, VersionReglas,
       RelacionesVerificables, VerificablesInscritas, PrecisionPct, ExhaustividadPct, GruposPropuestos
FROM bi.vw311_ResumenEscenario
WHERE Escenario IN ('HIST_FINAL','PLAN_FINAL','PILOTO_LOCAL_EXANTE')
ORDER BY Escenario, PeriodoKey;

PRINT '500.8c - Planificación por escenario y período';
SELECT p.Escenario, p.PeriodoKey, s.FechaCorte, MIN(p.Metodo) AS Metodo, COUNT(*) AS Asignaturas,
       SUM(p.DemandaPotencial) AS Potencial, CAST(SUM(p.DemandaProyectada) AS decimal(18,1)) AS Proyectada,
       SUM(p.CuposPlanificados) AS Cupos, SUM(p.CuposAsignadosConocidos) AS Asignados,
       SUM(p.CuposReserva) AS Reserva, SUM(p.GruposPlanificados) AS Grupos, SUM(p.RealObservado) AS Real
FROM dw.PlanificacionDosCapas322 p
JOIN dw.EscenarioDemandaV2 s ON s.Escenario = p.Escenario AND s.PeriodoKey = p.PeriodoKey
GROUP BY p.Escenario, p.PeriodoKey, s.FechaCorte
ORDER BY p.Escenario, p.PeriodoKey;

PRINT '500.8d - Identidad asignados + reserva = cupos (debe dar 0)';
SELECT COUNT(*) AS FilasQueNoCuadran
FROM dw.PlanificacionDosCapas322
WHERE CuposAsignadosConocidos + CuposReserva <> CuposPlanificados;
GO
