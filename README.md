# Data Mart de demanda académica — UCC, Sede Managua (turno diurno)

Implementación del Data Mart para estimar la demanda académica potencial y proyectada y
planificar grupos y cupos del turno diurno.

- **Motor:** Microsoft SQL Server 2016 (nivel de compatibilidad 130).
- **Base:** `DM_DemandaAcademica` (esquemas `dw`, `etl` y `bi`).
- **Fuente:** SIAGES, base `REGISTRO`, **solo lectura**.
- **Visualización:** Apache Superset, conectado solo a las vistas `bi`.

## Directorios

| Directorio | Descripción | Contenido |
|---|---|---|
| `database/` | Esquemas, tablas, vistas, procedimientos, funciones e índices | `100_Estructura_Base.sql`: esquemas, dimensiones, matrícula histórica y bitácora |
| `etl/` | Extracción, transformación, carga y orquestación | `110_Carga_Dimensiones.sql`, `120_Matricula_Historica.sql`, `500_Orquestacion_Calculo.sql` |
| `models/` | Estimación de demanda y planificación académica | `310_ReglasAcademicas_v5.sql` (demanda potencial y distribución), `320_EvaluacionPronosticos_Referencia_v1.sql` (demanda proyectada), `322_Planificacion_DosCapas_v3.sql` (medida para planificar, cupos, reserva y grupos) |
| `automation/` | SQL Server Agent | `700_Procedimientos_Automatizacion.sql` y `710_Trabajos_Agente_SQL.sql`: trabajo diario (02:00) con dos pasos: actualización del plan y cierre en la fecha de corte |
| `superset/` | Configuraciones, datasets y tableros | `327_Vista_Planificacion_Carrera_v1.sql` y exportaciones (ver `PENDIENTE_exportar.md`) |
| `tests/` | Pruebas y validación técnica | 321, 323, 325, 326 y 328 (ver `tests/README.md`) |
| `deployment/` | Instalación y despliegue | `000_Instalacion.sql` (modo SQLCMD) y `900_Reversion_v3.sql` |

## Instalación

Ejecutar `deployment/000_Instalacion.sql` en modo SQLCMD, indicando la ruta del repositorio.
El script instala los objetos y ejecuta el cálculo en este orden:

1. `database/100` → 2. `etl/110` → 3. `etl/120` → 4. `models/310` → 5. `models/320` → 6. `models/322` → 7. `superset/327` → 8. `etl/500` → 9. `automation/700` → 10. `automation/710`

Resultado esperado del plan 2026-IIIC (escenario `PLAN_FINAL`, período 48): potencial 1 051;
proyectada 1 972,9; 1 975 cupos (1 024 asignados y 951 de reserva); 136 grupos en 143 asignaturas.

## Configuración vigente

| Componente | Parámetros |
|---|---|
| Demanda potencial | `@Poblacion = 'AUTO'`, `@BloquesProgresion = 1`, `@AlinearBloqueCiclo = 2`, reglas `310.v5` |
| Demanda proyectada | Ingenuo estacional con tendencia: `y(T−3) × Tot(T−1) / Tot(T−4)` |
| Medida para planificar | `HIBRIDO_BRECHA`, `@UsarEquivalencias = 2` |
| Grupos | Por asignatura; mínimo de apertura 3, capacidad 30 |

## Reversión

`deployment/900_Reversion_v3.sql` retira los objetos de cálculo (310, 320, 322 y 327) y sus resultados;
conserva `database/100`. Antes, elimine el trabajo del Agente (instrucciones al final de `automation/710`). **Es destructivo:** respalde la base y obtenga autorización antes de ejecutarlo.

## Consideraciones

- `dw.DimPeriodo` se cargó una vez con el catálogo de períodos de SIAGES; registre cada período nuevo antes de `etl/500`.
- `etl/110` inserta asignaturas nuevas sin nombre; la equivalencia por nombre solo se aplica a las que lo tienen.
- `etl/120` usa los períodos terminados antes del 21/09/2026 (fecha de la copia de SIAGES); actualice esa fecha al renovar la copia.
- `etl.usp312_CompararV1V2` (en `models/310`) compara con el proceso anterior y no forma parte del cálculo vigente.
- El calendario asume tres cuatrimestres regulares por año.
