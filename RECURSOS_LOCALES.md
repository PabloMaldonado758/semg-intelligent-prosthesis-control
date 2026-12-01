# Recursos locales excluidos

Para ejecutar el agente con los modelos existentes, restaurar desde una copia
local completa del proyecto:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\restaurar_recursos_locales.ps1 -Origen "RUTA_DE_LA_COPIA_COMPLETA"
```

El script copia `agent-matlab/dataset`, `models` y `vendor` cuando existen.
No descarga datos ni envía información. Los recursos privados permanecen
ignorados por Git; MyoMex conserva su código y licencia incluidos.

El diseño actual de `time_llm_config.m` espera la sesión
`agent-matlab/dataset/P001/20261028_125439/`, con los checkpoints
`analysis/time_llm_direction_v2.pt`, `analysis/time_llm_direction.pt` y
`analysis/baseline_model.mat`, y el CSV indicado en esa configuración.
Para otros modelos o sesiones, cambiar las rutas de la configuración.

La inferencia Python requiere la configuración y el tokenizador de DistilGPT-2
en `models/hf_cache`. Entrenar desde cero también requiere sus pesos base;
la copia local original no incluye todos esos pesos base.

El SDK se instala/restaura en `vendor/myo-sdk-win-0.9.0`, respetando sus términos.
Los binarios MEX de MyoMex no se publican en esta distribución; restaurarlos
desde una instalación compatible o seguir sus instrucciones de compilación.
Para usar Myo hay que instalar Myo Connect en Windows.

Los archivos sEMG y resultados locales se excluyeron de esta exportación. Si se
decide publicar datos de investigación, preparar antes una distribución de datos
separada. Los checkpoints superan 200 MB cada uno y no van en Git ordinario.
