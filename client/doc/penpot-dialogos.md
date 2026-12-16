# Diálogos de Godot en Penpot (Cirya DS)

Fichero: Cirya DS, `585a0d18-a204-8154-8009-19816b5ebe77`, equipo «Cirya Palantír», en design.penpot.dev.
Medidas sacadas ejecutando `GameOverDialog.gd` y `DemoPanel._ask_for_list()` en un
proyecto mínimo aparte (1920 × 1080, `Theme.tres`); los colores de los botones y la lista,
de las texturas del tema por defecto de Godot 3.5.3.

La ventana, los botones, la lista y su barra vienen ya de Penpot, con `tools/penpot/sync.py`, y valen para todos los diálogos. Cómo se
traen está en [tools/penpot/README.md](../../tools/penpot/README.md); esta nota explica cómo son los diálogos.

## Dónde está

| Página | Qué |
|---|---|
| Pantallas | `Partida — Fin de la partida` (0, 3600) y `Demo — Insertar movimientos` (2040, 3600) |
| Componentes | `Dialog Window` (Closable True/False), `Text Area`, `Scroll Bar`, y 5 variantes nuevas de `Button` (Size=Fit, Hierarchy=Dialog, State=Default/Hover/Pressed/Focus/Disabled) |
| Recursos | `Icon`, variante Glyph=Close |
| Fundamentos | muestras de los tokens semánticos nuevos (salvo las sombras) |

## Capa de Penpot → nodo de Godot

### game-over → `UI/GameOver` (AcceptDialog, ui/GameOverDialog.gd), rect 405 × 209

| Penpot | Godot |
|---|---|
| `window` / `panel` | stylebox `WindowDialog/panel` de `Theme.tres`: `dialog_window.tres`, que recorta `dialog-window.svg` |
| `window` / `title-bar` | la parte de arriba de `dialog-window.svg` |
| `window` / `title-bar` / `title` | `window_title`; `title_font`, `title_color`, `title_height` = 20 |
| `label` | `get_label()`: `dialog_text`, cuatro líneas en un solo Label |
| `buttons` | el HBoxContainer interno (`get_ok().get_parent()`) |
| `buttons/rematch` | nodo `Rematch` |
| `buttons/no-rematch` | nodo `NoRematch` |
| `buttons/ok` | `get_ok()` |

### insert-moves → `UI/InsertMoves` (ConfirmationDialog, ui/DemoPanel.gd `_ask_for_list`), rect 724 × 440

| Penpot | Godot |
|---|---|
| `window` / `title-bar` / `close` | `get_close_button()`, iconos `WindowDialog/close` y `close_highlight`: `dialog-close.svg` |
| `column` | el VBoxContainer (sin nombre en el código) |
| `column/about` | el Label de ayuda (sin nombre en el código) |
| `column/list` | `List` (TextEdit, `rect_min_size` 460 × 300) |
| `column/list/scroll-bar` | el VScrollBar interno del TextEdit |
| `column/error` | `Error` (Label, color `CLOCK_SHORT` = color.text.danger). Su texto de ejemplo está oculto; el hueco de 34 px se ve |
| `buttons/cancel`, `buttons/ok` | `get_cancel()`, `get_ok()` |

## Tokens → tema de Godot

| Token | Godot |
|---|---|
| color.text.default | `Label/font_color` |
| color.text.control, -hover | `Button/font_color`, `font_color_hover`, `TextEdit/font_color` |
| color.text.disabled-faint | `Button/font_color_disabled` |
| color.action.bg | fondo del panel, en `dialog-window.svg` y `dialog-window-schematic.svg` |
| color.banner.bg | fondo de la barra; cambia con la vista, uno en cada SVG |
| color.banner.fg | `WindowDialog/title_color`: en `Theme.tres` el de la vista Historia, en `UI.gd` (`SCHEMATIC_DIALOG_TITLE`) el de la esquemática |
| color.dialog.close | apunta a color.banner.fg: `dialog-close.svg` en la vista Historia y `dialog-close-schematic.svg` en la esquemática |
| color.dialog.border, title-border | bordes del panel y de la barra, en los dos SVG |
| color.dialog.action-border* | bordes de los `dialog-button*.svg`, uno por estado: `Button/styles` de `Theme.tres` |
| color.dialog.field, field-border | `dialog_list.tres`: `TextEdit/styles/normal` de `Theme.tres` |
| color.scroll.* | `dialog-scroll.svg` (track, track-border, edge) y `dialog-scroll-grabber.svg`: `VScrollBar` y `HScrollBar` de `Theme.tres` |
| spacing.dialog.inset | `Dialogs/margin` = 8 |
| spacing.dialog.gap | el hueco de 8 px entre el contenido y los botones, medido |
| spacing.dialog.separation | `HBoxContainer/separation` y `VBoxContainer/separation` = 4 |
| size.dialog.title-bar | `WindowDialog/title_height` = 20 |
| type.dialog.text | Alegreya 24; 34 px de fuente + `Label/line_spacing` 3 = 37 |
| type.dialog.list | Alegreya 24; 34 px de fuente + `TextEdit/line_spacing` 4 = 38 |
| shadow.dialog | los primeros rectángulos de cada SVG de la ventana, uno por píxel de distancia |
| shadow.dialog-action | lo mismo, en los `dialog-button*.svg` |

## Lo que no casa del todo

- **La ventana.** Un StyleBoxFlat no puede pintar el panel y la barra, que tienen fondo y borde distintos, así que van en un SVG
  cortado en nueve, que dibuja `sync.py`.
- **La vista esquemática.** `UI.gd` pone otro tema, con `dialog_window_schematic.tres` y el título en blanco, como el tema
  Esquemático de Penpot.
- **Degradado de los botones.** Está puesto a mano en el componente, porque no puede ser un token.
- **Foco de los botones.** Godot lo pinta encima del botón, así que de la variante Focus solo se trae el borde: el relleno es el de
  Default.
- **Barra de título.** Godot la dibuja fuera del rect, 20 px por encima (`expand_margin_top`). La letra mide 34 px y la barra 20,
  así que la «p» se sale por abajo también en el juego.
- **Tamaño de `window`.** Al cambiar el componente `Dialog Window`, Penpot puede devolver la ventana de las pantallas a su tamaño
  original: se estira otra vez hasta cubrir el diálogo, con 20 px de más por arriba.
- **Anchos.** Godot redondea el avance de cada letra: los textos largos le salen hasta 9 px más anchos. `game-over` mide 403 en
  vez de 405; `insert-moves` mide 724, como en Godot, porque la lista está fija a 708.
- **Altura del texto.** `label` lleva márgenes de -2 y -1 px para caer donde Godot; no tienen token.
- **Ancho de la lista.** En Godot la lista toma el ancho del texto de ayuda; en Penpot es fijo.
- **Scroll.** Posición y tamaño del `grabber` son un ejemplo (línea 7 de 26). En Godot salen de value, page y max_value.
- **Centrado.** En Godot el diálogo se centra al cambiar el texto; en Penpot crece hacia la derecha.
- **Foco.** El marco azul del foco existe en `Button`. En el TextEdit apenas se nota y no tiene variante.
- **Icono de cerrar.** El token `size.dialog.close` existe, pero no está enlazado al icono, que mide 18 px a mano.
- **HUD.** Las dos pantallas llevan solo el fondo y el diálogo, no los paneles de alrededor.

## Inglés

Cabe todo. Probado en una copia, ya borrada: `game-over` pasa a 427 (434 en Godot). `insert-moves` se queda en 724
(598 en Godot), porque la lista es de ancho fijo.
