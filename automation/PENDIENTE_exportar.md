# automation/ — SQL Server Agent

Agregar aquí los trabajos creados en el servidor institucional (caso de prueba CP-08):

| Archivo esperado | Contenido |
|---|---|
| `700_Job_Actualizacion_Periodica.sql` | Ejecuta `etl/110` y `etl/500` en horario de baja actividad. |
| `710_Job_Cierre_Fecha_Corte.sql` | Conserva el escenario oficial del período en la fecha de corte. |

**Cómo obtenerlos:** SSMS → *Agente SQL Server → Trabajos* → clic derecho sobre cada trabajo →
*Incluir trabajo como → CREATE To → Archivo*.

Antes de guardar, revisar que no contengan contraseñas ni cuentas personales.
