/* =====================================================================
   328_Verificacion_RF08_v1.sql   (versión 328.v1, 01/12/2026)
   Verifica el criterio de aceptación del RF-08 contra lo que guarda
   etl.usp322_PlanificarDosCapas en dw.PlanificacionDosCapas322:
     (1) asignados + reserva = cupos planificados, por asignatura;
     (2) "la reserva es cero cuando la demanda proyectada no supera a la
         potencial";
     (3) "las asignaturas por debajo del mínimo figuran sin grupo y
         conservan su demanda".
   SOLO LECTURA: no crea, modifica ni elimina objetos. REGISTRO no se usa.
   SQL Server 2016 (nivel 130).
   ===================================================================== */
USE DM_DemandaAcademica;
SET NOCOUNT ON;

/* 328.A  Identidad asignados + reserva = cupos (debe dar 0 filas que no cuadran) */
PRINT '328.A - Identidad por asignatura';
SELECT Escenario, PeriodoKey,
       COUNT(*) AS Asignaturas,
       SUM(CASE WHEN CuposAsignadosConocidos + CuposReserva <> CuposPlanificados THEN 1 ELSE 0 END) AS FilasQueNoCuadran,
       SUM(CASE WHEN CuposReserva < 0 THEN 1 ELSE 0 END) AS ReservaNegativa
FROM dw.PlanificacionDosCapas322
GROUP BY Escenario, PeriodoKey
ORDER BY Escenario, PeriodoKey;

/* 328.B  Asignaturas sin grupo que conservan cupos (punto 3) */
PRINT '328.B - Asignaturas sin grupo con cupos planificados';
SELECT Escenario, PeriodoKey,
       SUM(CASE WHEN GruposPlanificados = 0 AND CuposPlanificados > 0 THEN 1 ELSE 0 END) AS AsignaturasSinGrupoConCupos,
       SUM(CASE WHEN GruposPlanificados = 0 THEN CuposPlanificados ELSE 0 END)        AS CuposEnSinGrupo,
       SUM(CASE WHEN GruposPlanificados = 0 THEN CuposAsignadosConocidos ELSE 0 END)  AS AsignadosEnSinGrupo,
       SUM(CASE WHEN GruposPlanificados = 0 THEN CuposReserva ELSE 0 END)             AS ReservaEnSinGrupo,
       SUM(CASE WHEN GruposPlanificados = 0 THEN DemandaPotencial ELSE 0 END)         AS PotencialEnSinGrupo,
       SUM(CuposPlanificados) AS CuposTotales,
       SUM(CASE WHEN GruposPlanificados > 0 THEN CuposPlanificados ELSE 0 END)        AS CuposEnAsignaturasConGrupo,
       SUM(GruposPlanificados) AS Grupos
FROM dw.PlanificacionDosCapas322
GROUP BY Escenario, PeriodoKey
ORDER BY Escenario, PeriodoKey;

/* 328.C  Origen de la reserva (punto 2): parte que viene de estudiantes
          identificados sin cupo asignado (potencial − asignados) y parte
          que viene del excedente proyectado */
PRINT '328.C - Origen de la reserva por escenario y período';
SELECT Escenario, PeriodoKey,
       SUM(DemandaPotencial)                                AS Potencial,
       CAST(SUM(DemandaProyectada) AS decimal(18,1))        AS Proyectada,
       CASE WHEN SUM(DemandaProyectada) > SUM(DemandaPotencial) THEN 'PROYECTADA > POTENCIAL'
            ELSE 'PROYECTADA <= POTENCIAL' END              AS Situacion,
       SUM(CuposAsignadosConocidos)                         AS Asignados,
       SUM(CuposReserva)                                    AS Reserva,
       SUM(DemandaPotencial - CuposAsignadosConocidos)      AS PotencialSinCupoAsignado,
       SUM(CuposReserva) - SUM(DemandaPotencial - CuposAsignadosConocidos) AS ReservaPorExcedenteProyectado
FROM dw.PlanificacionDosCapas322
GROUP BY Escenario, PeriodoKey
ORDER BY Escenario, PeriodoKey;

/* 328.D  Asignaturas con reserva > 0 aunque su proyectada no supera a su
          potencial (lectura asignatura por asignatura del criterio) */
PRINT '328.D - Reserva en asignaturas cuya proyectada no supera a la potencial (PLAN_FINAL 48)';
SELECT COUNT(*) AS Asignaturas,
       SUM(CuposReserva) AS Reserva
FROM dw.PlanificacionDosCapas322
WHERE Escenario = 'PLAN_FINAL' AND PeriodoKey = 48
  AND DemandaProyectada <= DemandaPotencial AND CuposReserva > 0;

/* 328.E  Detalle de las asignaturas sin grupo con cupos en el plan 2026-IIIC */
PRINT '328.E - Detalle PLAN_FINAL 48: asignaturas sin grupo con cupos';
SELECT a.CLASE_REL AS CodigoAsignatura, a.NombreAsignatura,
       p.DemandaPotencial, CAST(p.DemandaProyectada AS decimal(18,1)) AS DemandaProyectada,
       CAST(p.DemandaPlanificar AS decimal(18,1)) AS DemandaPlanificar,
       p.CuposPlanificados, p.CuposAsignadosConocidos, p.CuposReserva, p.GruposPlanificados
FROM dw.PlanificacionDosCapas322 p
JOIN dw.DimAsignatura a ON a.AsignaturaKey = p.AsignaturaKey
WHERE p.Escenario = 'PLAN_FINAL' AND p.PeriodoKey = 48
  AND p.GruposPlanificados = 0 AND p.CuposPlanificados > 0
ORDER BY p.CuposPlanificados DESC, a.CLASE_REL;
