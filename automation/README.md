# automation/ — SQL Server Agent

| Orden | Script | Contenido |
|:-:|---|---|
| 1 | `700_Procedimientos_Automatizacion.sql` | `etl.usp700_CargarDimensiones`, `etl.usp701_ActualizarPlanificacion`, `etl.usp702_CerrarPeriodo`. Cada ejecución se registra en `etl.BitacoraProceso`. |
| 2 | `710_Trabajos_Agente_SQL.sql` | Crea el trabajo `DM_UCC - Actualizacion diaria` y su programación. |

**Trabajo `DM_UCC - Actualizacion diaria`** (diario, 02:00)

| Paso | Qué hace |
|:-:|---|
| 1 | Carga dimensiones nuevas, consolida la matrícula y recalcula el plan del período siguiente (`PLAN_FINAL`). Si falla, el trabajo se detiene. |
| 2 | Verifica el cierre: solo el día de la fecha de corte guarda una vez el escenario `OFICIAL` del período; los demás días no hace cambios. |

**Dónde queda el escenario OFICIAL:** en la base de datos, como respaldo del plan con que se decidió el período,
en las mismas tablas que los demás escenarios, con `Escenario = 'OFICIAL'`: `dw.EscenarioDemandaV2`,
`dw.DemandaPotencialV2`, `dw.AsignacionDemandaV2` y `dw.PlanificacionDosCapas322`. El tablero de Superset no cambia.
Para consultarlo:

```sql
SELECT * FROM bi.vw322_PlanificacionDosCapas WHERE Escenario = 'OFICIAL';
```

El horario es una propuesta en horas de baja actividad; se ajusta con el área de Sistemas.

Prueba CP-08: `EXEC msdb.dbo.sp_start_job @job_name = N'DM_UCC - Actualizacion diaria';` y revisar `etl.BitacoraProceso`.
