# AGENTS.md

Guía para agentes que trabajen en este repo. El código y los comentarios van en inglés; la UI y la documentación para el usuario, en español.

## Qué es

App de barra de menú para macOS (`arm64`, macOS 14+) que mueve ventanas al hacer Force Click en el trackpad. Swift Package Manager, Swift 6 en modo de concurrencia estricto, sin Xcode ni dependencias.

## Compilar y correr

```bash
./build.sh                 # release, firma con "ClickNMove Dev" si existe, abre la app
CONFIG=debug ./build.sh    # incluye Simulation.swift
NO_LAUNCH=1 ./build.sh     # solo compila
```

`build.sh` arma `build/ClickNMove.app` con `Resources/Info.plist` y lo firma. No hay tests automáticos: verificá con el modo de simulación (abajo) y con el registro.

## Estructura

`Sources/ClickNMove/`:

| Archivo | Responsabilidad |
| --- | --- |
| `ClickNMoveApp.swift` | Punto de entrada (`@main`). |
| `AppDelegate.swift` | Conecta todo; pide Accesibilidad y espera el permiso antes de instalar el event tap. |
| `Multitouch.swift` | ABI privada de MultitouchSupport (`MTTouch`, 96 bytes) cargada con `dlopen`/`dlsym`. |
| `TouchMonitor.swift` | Callback de frames en un hilo privado; suma la presión, detecta el cruce del umbral con histéresis. |
| `DragController.swift` | Sesión de arrastre: arranca con el Force Click, calcula el origen y decide qué eventos se bloquean. |
| `MouseEventTap.swift` | `CGEventTap` de sesión en el run loop principal. |
| `Window.swift` | Encuentra la ventana (`AXWindow`, `ScreenWindow`) y la mueve fuera del hilo principal (`WindowMover`). |
| `StatusMenuController.swift` | `NSStatusItem` y menú: lectura en vivo, umbral, dedos, pausa. |
| `Settings.swift` | Preferencias en `UserDefaults`. |
| `Log.swift` | `Logger` con subsystem `dev.franelfers.ClickNMove`. |
| `Simulation.swift` | Solo `DEBUG`: ensayo de arrastre con eventos sintéticos. |

## Decisiones que no hay que deshacer

Cada una corrigió un bug real.

- **La posición del cursor sale del event tap**, no de `CGEvent(source: nil).location`. Esta última queda vieja después de un arrastre con eventos bloqueados, y en el trackpad el siguiente clic puede empezar sin ningún `mouseMoved` en el medio. Resultado: la ventana se adelantaba al cursor y a veces se movía la de atrás.
- **La ventana se busca en el punto del clic** (`press.location`), no donde está el cursor al llegar al umbral.
- **El orden de ventanas sale de `CGWindowListCopyWindowInfo`**, no de `AXUIElementCopyElementAtPosition`: el hit test de AX lo responde cada app y a veces devuelve una ventana de abajo. La ventana AX se empareja por `CGWindowID` con `_AXUIElementGetWindow` (privada) y, si falla, por frame.
- **Se saltean las ventanas de capa ≥ Dock al buscar**: el Dock tiene una ventana transparente que cubre toda la pantalla. Si el clic cayó de verdad en el Dock o la barra de menú (lo confirma el hit test de AX por PID), no se mueve nada.
- **Al empezar el arrastre se envía un drag + up sintético directo al PID** (`postToPid`) en el punto del clic, para que la app no quede seleccionando texto. `postToPid` no mueve el cursor; `post(tap:)` sí.
- **Mientras dura la sesión se bloquean** `*MouseDragged`, `*MouseUp` y los eventos de presión (tipo 34, para evitar Look Up).
- **`WindowMover` coalesce** a la última posición pedida en una cola serial.

## Firma y permisos

- macOS ata el permiso de Accesibilidad a la designated requirement de la firma. Con firma ad-hoc cambia en cada build y el permiso deja de valer aunque el toggle siga activado.
- `make-cert.sh` crea un certificado autofirmado "ClickNMove Dev" en el llavero de inicio de sesión. Con él la requirement queda fija (`certificate leaf = H"..."`).
- Para limpiar un permiso trabado: `tccutil reset Accessibility dev.franelfers.ClickNMove`.
- Recompilar con `build.sh` mata la instancia anterior y abre la nueva.

## Depurar

Registro en vivo:

```bash
log stream --info --predicate 'subsystem == "dev.franelfers.ClickNMove"'
```

En zsh usá `/usr/bin/log`: `log` choca con un builtin.

Simulación (solo con `CONFIG=debug`): la app escucha la notificación distribuida `dev.franelfers.ClickNMove.simulate` con objeto `"x,y,dx,dy"`. Aprieta en (x, y), mueve un poco, dispara el Force Click, arrastra (dx, dy), suelta y registra con categoría `sim` el origen esperado y el real. Para dispararla:

```swift
import Foundation
DistributedNotificationCenter.default().postNotificationName(
    .init("dev.franelfers.ClickNMove.simulate"), object: "400,300,120,60",
    userInfo: nil, deliverImmediately: true)
```

Limitación: los eventos sintéticos actualizan la posición del cursor en el sistema y el trackpad real no siempre, así que algunos bugs solo aparecen con hardware. Ante la duda, pedile al usuario que lo reproduzca con el registro abierto.

## Convenciones

- Swift 6 estricto: estado compartido entre hilos con `OSAllocatedUnfairLock`; tipos de CF/AX envueltos en structs `@unchecked Sendable`; callbacks de C sin capturas.
- Sin código legacy ni APIs deprecadas. Sin dependencias externas.
- El umbral de presión no tiene unidad conocida: se calibra con la lectura en vivo del menú.
