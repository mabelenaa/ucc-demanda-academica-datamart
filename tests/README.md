# tests/ — Pruebas y validación técnica

Ejecutar después de `etl/500_Orquestacion_Calculo.sql`. Son de solo lectura, salvo 323 y 326,
que reescriben temporalmente el escenario `HIST_FINAL` y lo restauran al terminar.

| Script | Valida | Resultado esperado (tesis) |
|---|---|---|
| `321_Evaluacion_Hibrida_v1.sql` | Selección de la medida para planificar | Híbrido por brecha: WAPE 64,80 %, sesgo −1,37 % |
| `323_Evaluacion_Equivalencias_v3.sql` | Efecto de las equivalencias | Híbrido con equivalencias: WAPE 61,21 % |
| `325_Evaluacion_Proyectada_Multianual_v1.sql` | Ventanas de 1, 2 y 3 años | 1 año, el menor error |
| `326_Metricas_Error_Proyectada_v1.sql` | MAE, RMSE, WAPE, sesgo y cobertura | MAE 6,54; RMSE 13,91; cobertura 92,91 % |
| `328_Verificacion_RF08_v1.sql` | Cupos asignados, reserva y asignaturas sin grupo (RF-08) | 0 filas que no cuadran |
