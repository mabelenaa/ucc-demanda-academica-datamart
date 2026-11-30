# Data Mart - Demanda Académica UCC

## Descripción

Data Mart para la estimación de demanda académica
y planificación de grupos y cupos del turno diurno
en la Universidad de Ciencias Comerciales (UCC),
Sede Managua.

La solución integra información académica procedente
del sistema SIAGES mediante procesos ETL, un modelo
dimensional y componentes analíticos que apoyan la
planificación académica institucional.

## Tecnologías utilizadas

- Microsoft SQL Server Enterprise 2016
- Transact-SQL (T-SQL)
- SQL Server Agent
- Apache Superset
- Docker
- Git y GitHub

## Componentes funcionales

- Integración y transformación de datos académicos.
- Almacenamiento mediante un modelo dimensional.
- Análisis histórico de matrícula.
- Estimación de demanda potencial.
- Estimación de demanda proyectada.
- Aplicación de reglas de elegibilidad académica.
- Planificación de grupos y cupos.
- Visualización de indicadores académicos.

## Estructura del repositorio

| Directorio | Descripción |
|------------|-------------|
| database/ | Esquemas, tablas, vistas, procedimientos, funciones e índices. |
| etl/ | Procesos de extracción, transformación, carga y orquestación. |
| models/ | Lógica de estimación de demanda y planificación académica. |
| automation/ | Automatización mediante SQL Server Agent. |
| superset/ | Configuraciones, datasets y tableros analíticos. |
| tests/ | Scripts de pruebas y validación técnica. |
| deployment/ | Scripts de instalación y despliegue. |

## Requisitos técnicos

- SQL Server 2016 o entorno compatible con los scripts.
- Acceso autorizado a las fuentes de datos académicos.
- SQL Server Agent para la ejecución programada.
- Docker para el entorno de Apache Superset.
- Controlador compatible para la conexión a SQL Server.

## Seguridad y confidencialidad

El repositorio contiene exclusivamente código fuente
y archivos de configuración técnica autorizados.

No se incluyen datos personales de estudiantes,
credenciales de acceso, respaldos de bases de datos
ni registros académicos institucionales.

## Contexto académico

Proyecto de grado de Ingeniería en Sistemas.

Universidad de Ciencias Comerciales (UCC).
Sede Managua, Nicaragua.
2026.
