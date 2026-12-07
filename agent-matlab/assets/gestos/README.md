# Animaciones de los gestos

La GUI de captura (`dataset_gui.m`) muestra estos GIF en la tarjeta **Gesto a realizar**:
`relax.gif`, `open.gif`, `close.gif`, `close_then_open.gif` y `open_then_close.gif`.

**Postura que muestran:** vista lateral del brazo derecho. El brazo va junto al cuerpo, con el codo a 90° y el pulgar hacia arriba. Desde afuera se ve el dorso de la mano. El Myo está en la cara externa del antebrazo, con el logo hacia afuera y alineado con el dedo medio. En reposo los dedos quedan ligeramente flexionados.

Cada animación dura lo mismo que la toma: reposo inicial en azul, gesto en verde y, en las inversiones, segundo gesto en naranja. Al final hay 0,8 s de vuelta a reposo antes de repetirse. La GUI reinicia la animación al comenzar la grabación.

Si cambia las duraciones en `dataset_config.m`, cambie las constantes al inicio de `generar_gifs_gestos.py` y regenere:

```
python generar_gifs_gestos.py
```

Requiere numpy, pillow y `rsvg-convert` (librsvg). Usa la fuente Inter si está instalada.
