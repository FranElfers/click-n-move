# ClickNMove

App de barra de menú para macOS que mueve ventanas con **Force Click**: apretás fuerte sobre una ventana y la arrastrás, sin teclas. Inspirada en [easy-move-resize](https://github.com/dmarcotte/easy-move-resize).

![Moviendo una ventana con Force Click](docs/demo.gif)

Requiere Apple Silicon, trackpad Force Touch, macOS 14 y las Command Line Tools de Xcode.

## Instalación

```bash
./make-cert.sh   # una sola vez
./build.sh
```

La primera vez activá ClickNMove en *Ajustes del Sistema → Privacidad y seguridad → Accesibilidad*.

## Uso

Force Click sobre una ventana y, sin soltar, arrastrá. Con ⌥ apretada, cambia el tamaño desde la esquina más cercana.

En el menú elegís cuántos dedos usar, la tecla para redimensionar, si está activado y si se abre al iniciar sesión.

## Problemas comunes

**Dejó de responder después de recompilar.** El permiso quedó atado a una firma vieja:

```bash
tccutil reset Accessibility dev.franelfers.ClickNMove
```

**Aparece "Buscar" al hacer Force Click.** Cambialo en *Ajustes del Sistema → Trackpad → Buscar y detectores de datos*.
