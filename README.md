# ClickNMove

App mínima de barra de menú para macOS que mueve ventanas con **Force Click**: apretás fuerte sobre cualquier parte de una ventana con el trackpad y la arrastrás, sin teclas modificadoras. Inspirada en [easy-move-resize](https://github.com/dmarcotte/easy-move-resize) y AnyDrag.

## Requisitos

- Mac con Apple Silicon (`arm64`) y trackpad Force Touch.
- macOS 14 o posterior.
- Command Line Tools de Xcode (Swift 6). No hace falta Xcode.

## Instalación

Creá una sola vez un certificado de firma propio, así el permiso de Accesibilidad sobrevive a cada recompilación:

```bash
./make-cert.sh
```

Compilá, firmá y abrí la app:

```bash
./build.sh
```

La primera vez macOS pide permiso de **Accesibilidad**: activá ClickNMove en *Ajustes del Sistema → Privacidad y seguridad → Accesibilidad*. La app lo detecta sola, sin reiniciarla.

El `.app` queda en `build/ClickNMove.app`.

### Opciones de `build.sh`

| Variable | Efecto |
| --- | --- |
| `SIGN_IDENTITY="Otro Cert"` | Firma con otra identidad del llavero. Sin certificado, firma ad-hoc (`-`). |
| `CONFIG=debug` | Build de depuración, con el modo de simulación. |
| `NO_LAUNCH=1` | Solo compila, no abre la app. |

## Uso

1. Hacé Force Click (clic profundo) sobre una ventana.
2. Sin soltar, mové el dedo: la ventana sigue al cursor.
3. Soltá para terminar.

Para **cambiar el tamaño**, mantené apretada ⌥ Opción mientras hacés el Force Click. La ventana se divide en cuatro por su centro: la esquina del cuarto donde apretaste sigue al cursor y la opuesta queda fija.

Desde el ícono de la barra de menú:

- **Presión / pico / dedos**: lectura en vivo del trackpad, para calibrar.
- **Umbral**: presión a partir de la cual se activa el arrastre.
- **Umbral = 80 % del pico**: hacé un Force Click con el menú abierto y usá este ítem para calibrar rápido.
- **1 dedo / 2 dedos**: cuántos dedos tienen que estar apoyados.
- **Redimensionar con**: la tecla para cambiar el tamaño (⌥, ⌘, ⌃ o ⇧).
- **Activado**: pausa o reanuda.

## Problemas comunes

**Dejó de responder después de recompilar, aunque el permiso figura activado.** El permiso quedó atado a una firma vieja. Pasa con firma ad-hoc; usá `./make-cert.sh`. Para limpiarlo:

```bash
tccutil reset Accessibility dev.franelfers.ClickNMove
```

Después abrí la app de nuevo y volvé a dar el permiso.

**Aparece "Buscar" (Look Up) o la vista rápida al hacer Force Click.** Es la acción del sistema para el clic profundo. Podés cambiarla en *Ajustes del Sistema → Trackpad → Buscar y detectores de datos*.

**Al hacer Force Click sobre un botón, el botón se activa.** Al empezar el arrastre la app le entrega a la ventana un clic completo en el punto apretado, para que no quede seleccionando texto mientras la movés.
