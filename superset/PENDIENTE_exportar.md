# superset/ — Apache Superset

Ya incluido:
- `327_Vista_Planificacion_Carrera_v1.sql`: vista `bi.vw327_PlanificacionCarrera` (planificación por carrera).

Agregar:

| Archivo esperado | Cómo obtenerlo |
|---|---|
| `400_Vistas_Presentacion_v2.sql` | SSMS → *Tareas → Generar scripts* → vistas `bi` del script 400, incluida la fecha de corte junto al período. |
| `401_Estado_Estimacion_v1.sql` | Igual, con los objetos del script 401. |
| `dashboard_export.zip` | Superset → *Dashboards* → seleccionar el tablero → *Exportar* (incluye gráficos y datasets). |
| `seguridad_superset.md` | Roles y filtros por carrera (seguridad a nivel de fila), sin usuarios ni contraseñas. Caso CP-09. |

En `database/` agregar además `130_Seguridad_Roles.sql` (usuarios, roles y permisos de la base,
**sin contraseñas**): SSMS → *Generar scripts* → *Opciones avanzadas* → "Incluir permisos a nivel de objeto" = True.
