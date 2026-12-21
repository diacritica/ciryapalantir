# Los diálogos en Penpot (Cirya DS) y en Godot

Fichero: Cirya DS, `585a0d18-a204-8154-8009-19816b5ebe77`, equipo «Cirya Palantír», en design.penpot.dev.

Todos los diálogos del juego tienen la misma forma. En Godot son una sola escena, `ui/Dialog.tscn` con `ui/Dialog.gd`, y en Penpot se
componen igual en cada pantalla. La ventana viene de Penpot con `tools/penpot/sync.py`, y también los colores de los textos y
de los botones. Cómo se traen está en [tools/penpot/README.md](../../tools/penpot/README.md).

## Dónde está

| Página | Qué |
|---|---|
| Componentes | `Dialog Window`, la ventana: fondo `color.surface.dialog`, borde `color.border.subtle` de `border.panel`, esquinas `radius.0` y sombra. También `Text Area` y `Scroll Bar` |
| Pantallas | `Partida — Rendirse (confirmación)`, `Partida — Salir`, `Partida — Renunciar a la Hallacirya`, `Partida — Fin de la partida`, `Demo — Insertar movimientos`, `Demo — Cómo se juegan` y `Demo — Quién empieza` |
| Fundamentos | la muestra de `color.surface.dialog` |

## La composición

| Penpot | Godot (`ui/Dialog.tscn`) |
|---|---|
| el velo, `color.surface.card` | `Veil`. Para todo lo de detrás, salvo en el fin de la partida, que deja pasar el ratón para repasar los movimientos (`blocking`) |
| el tablero `*-dialog`: columna, relleno 28/48/32/48, hueco 20 | `Window` (PanelContainer con `ui/styles/modal_window.tres`) y `Box` |
| `window`, la copia de `Dialog Window`, absoluta y de borde a borde | el estilo de `Window` |
| `title`, Ribbon Title Medium de 290 | `Title` y `Label`: `set_title()`. La cinta solo crece si el texto no cabe |
| `question`, type.help 26, `color.text.parchment` | `Question`: `set_question()` |
| `result`, type.label.tag, `color.text.parchment` | `Result`: `set_result()` |
| `body`, type.label.tag, `color.text.muted` | `Body`: `set_body()` |
| `list`, la copia de `Text Area` | `Content`: `add_content()`, con el TextEdit que pone `DemoPanel` |
| `error`, `color.text.danger` | `Error`: `set_error()` |
| `actions`: fila con hueco de 56 | `Actions/Row`: `set_actions([[nombre, texto, tipo], …])` |
| Button Large/Ghost, de 250 | tipo `GHOST`, a partir de `Templates/Ghost` |
| Button Large/Ghost con la etiqueta en `color.text.danger` | tipo `DANGER`, a partir de `Templates/Danger` |
| Button Large/Primary/Ribbons, de 250 | tipo `PRIMARY`, a partir de `Templates/Primary`, con sus dos cintas |

Lo que no tiene texto no se ve. Las respuestas van de izquierda a derecha: primero las fantasma, luego la roja y por último la principal,
que lleva el foco para que Enter la elija. Con tres respuestas, las fantasma se ajustan a su texto, como en Penpot. Cada respuesta
avisa con `answered(nombre)` y cierra el diálogo, salvo las que están en `stays`. Escape da la respuesta de `cancel`. No hay cruz para
cerrar.

## Cada diálogo

| Pantalla | Nodo en `UI` | Respuestas |
|---|---|---|
| Partida — Rendirse (confirmación) | `ResignDialog` | `Resign` (roja), `Keep` (principal, Escape) |
| Partida — Salir | `Leave` | `Leave`, `Keep` (principal, Escape) |
| Partida — Renunciar a la Hallacirya | `Renounce` | `Renounce` (roja), `Back` (principal, Escape) |
| Partida — Fin de la partida | `GameOver` (`ui/GameOverDialog.tscn`, que hereda de `Dialog.tscn`) | `Menu`, `NoRematch`, `Rematch` (principal) mientras dura la oferta; luego `Menu` sola y principal |
| Demo — Insertar movimientos | `InsertMoves` | `Cancel` (Escape), `GoOn` (principal; se queda mientras la lista esté mal) |
| Demo — Cómo se juegan | `HowToPlay` | `Cancel` (Escape), `Keep`, `Clean` (principal) |
| Demo — Quién empieza | `WhoStarts` | `Cancel` (Escape), `Black`, `White` (principal) |

`Torneo — Listo para jugar` y `Torneo — Fin de la partida` usan la misma ventana y la misma forma, pero tienen escenas propias
(`ui/ReadyDialog.tscn` y `ui/TournamentOverDialog.tscn`) porque llevan jugadores, reloj o clasificación.

## Lo que no casa del todo

- **La sombra.** `modal_window.tres` lleva una sombra puesta a mano, parecida a la de Penpot. `sync.py` no la trae y avisa.
- **La ventana para elegir una imagen.** Es un FileDialog de Godot, la única ventana suya que queda. La visten el `WindowDialog` y el
  `Button` de `Theme.tres`, con los `dialog-window.svg` y `dialog-button*.svg` de siempre, que ya no tienen componente en Penpot.
