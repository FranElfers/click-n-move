# AGENTS.md

Código y comentarios en inglés; UI en inglés con traducción en `Resources/es.lproj`; documentación para el usuario en español. Swift 6 estricto, sin dependencias ni APIs deprecadas.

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

## Probar

No hay tests automáticos. Se prueba con la simulación de `Simulation.swift`, que solo existe en builds de depuración y mueve ventanas reales: devolvelas a su lugar al terminar.

1. `CONFIG=debug ./build.sh`
2. `swift scripts/windows.swift` lista las ventanas de adelante hacia atrás. Elegí un punto en la parte visible de una: la barra de título está unos 12 px debajo de `y`.
3. `scripts/simulate.sh X Y DX DY [resize]` aprieta en (X, Y), mueve +6, +3 antes del umbral, dispara el Force Click, arrastra (DX, DY) y suelta. Imprime la ventana de adelante en ese punto y el frame esperado contra el real (`SIM result … expected=… actual=…`).
4. Al terminar, volvé a la versión normal con `./build.sh`.

Casos a cubrir después de tocar el arrastre:

- **Mover** desde la barra de título y desde el contenido.
- **Arrastres encadenados**: el siguiente empieza donde terminó el anterior, (X + 6 + DX, Y + 3 + DY).
- **Ventana parcialmente tapada**: apretando en su parte visible tiene que moverse esa y no la de adelante.
- **Redimensionar** con `resize` desde cada cuarto de la ventana.
- **Achicar más allá del mínimo**: el `expected` no aplica; verificá que la esquina opuesta no se corrió.

Los eventos sintéticos actualizan la posición del cursor y el trackpad real no siempre, así que algunos bugs solo aparecen con hardware. En ese caso, pedile al usuario que lo reproduzca con el registro abierto.
