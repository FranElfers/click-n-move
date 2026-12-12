# AGENTS.md

Código y comentarios en inglés; UI y documentación para el usuario en español. Swift 6 estricto, sin dependencias ni APIs deprecadas.

## Compilar

```bash
./build.sh                 # release; mata la instancia anterior y abre la nueva
CONFIG=debug ./build.sh    # incluye Simulation.swift
NO_LAUNCH=1 ./build.sh     # solo compila
```

No hay tests automáticos: verificá con la simulación y el registro.

## Archivos no obvios

- `Multitouch.swift`: ABI privada de MultitouchSupport (`MTTouch`, 96 bytes, `AppDelegate` verifica el tamaño).
- `TouchMonitor.swift`: el callback corre en un hilo privado; el Force Click llega al main actor.
- `Window.swift`: `ScreenWindow` (orden de WindowServer), `AXWindow` (ventana AX) y `WindowMover` (mueve fuera del hilo principal, coalesciendo).
- `Simulation.swift`: solo `DEBUG`.

## Decisiones que no hay que deshacer

Cada una corrigió un bug real.

- **Posición del cursor desde el event tap**, no `CGEvent(source: nil).location`: esa queda vieja después de un arrastre con eventos bloqueados, y la ventana se adelantaba o se movía la de atrás.
- **La ventana se busca en el punto del clic**, no donde está el cursor al llegar al umbral.
- **Orden de ventanas con `CGWindowListCopyWindowInfo`**, no con el hit test de AX, que a veces devuelve una ventana de abajo. Se empareja con AX por `CGWindowID` (`_AXUIElementGetWindow`) o por frame.
- **Se saltean ventanas de capa ≥ Dock**: el Dock tiene una ventana transparente a pantalla completa. Si el clic cayó en el Dock o la barra de menú, no se mueve nada.
- **Al empezar, drag + up sintético con `postToPid`** en el punto del clic, para que la app no siga seleccionando texto. `post(tap:)` movería el cursor.
- **Al redimensionar, primero el tamaño y después la posición**, calculada con el tamaño que la app aceptó: si la app impone un mínimo, la esquina fija no se corre.
- **Durante la sesión se bloquean** `*MouseDragged`, `*MouseUp` y eventos de presión (tipo 34, evita Look Up).

## Permisos

El permiso de Accesibilidad queda atado a la firma. Con ad-hoc se rompe en cada build aunque el toggle siga activado; por eso `build.sh` firma con el certificado de `make-cert.sh`. Para destrabarlo: `tccutil reset Accessibility dev.franelfers.ClickNMove`.

## Depurar

```bash
/usr/bin/log stream --info --predicate 'subsystem == "dev.franelfers.ClickNMove"'
```

En zsh, `log` sin ruta choca con un builtin.

Simulación (`CONFIG=debug`): aprieta en (x, y), dispara el Force Click, arrastra (dx, dy), suelta y registra en la categoría `sim` el frame esperado y el real. Con `"x,y,dx,dy,resize"` simula la tecla de redimensionar.

```bash
swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(.init("dev.franelfers.ClickNMove.simulate"), object: "400,300,120,60", userInfo: nil, deliverImmediately: true)'
```

Los eventos sintéticos actualizan la posición del cursor y el trackpad real no siempre, así que algunos bugs solo aparecen con hardware: en ese caso, pedile al usuario que lo reproduzca con el registro abierto.
