# Cirya Online

Un juego de tablero a la manera de Tak, con un cliente en Godot 4.8 (GDScript) y un servidor en Go. El plan y el estado
del trabajo están en [PLAN_MULTIPLAYER.md](PLAN_MULTIPLAYER.md) (cada paso hecho lleva su nota "Hecho"),
[HACKATHON.md](HACKATHON.md) y [REFACTOR.md](REFACTOR.md). El protocolo entre los dos lados es
[server/doc/Protocol.md](server/doc/Protocol.md): si cambia, se actualiza en el mismo commit.

**El servidor es la única fuente de verdad.** El cliente anima y valida para responder al momento, pero el tablero que vale
es el de `status.board`.

## Cómo trabajamos

- Pablo escribe en español: respóndele en español. El código, sus comentarios y los mensajes de commit van en inglés, con
  el estilo del código que hay alrededor: comentarios para personas, frases completas, sin abreviaturas.
- **Commits solo cuando Pablo lo pide** ("Commit y push"). Un commit por tema, a su nombre (el usuario de git configurado),
  **sin** línea `Co-Authored-By`. Push a la rama de trabajo en el remoto `github`.
- "Lo pruebo antes" quiere decir que Pablo prueba a mano antes de commitear: no commitees hasta que lo diga.
- Sin refactor por refactor: un cambio de estructura se justifica con lo que ya duele o con lo que viene.

## Estructura

- `server/internal/cirya`: las reglas (tablero, jugadas en notación de Tak, fin de partida).
- `server/internal/app`: salas, partidas, relojes y revancha. `server/api`: el websocket. `server/cmd/cirya-bot`: un bot
  para los tests.
- `client/core`: lógica pura, sin escena y testeable (reglas, notación, estado del tablero, el bot y su tablero).
- `client/Match.gd` (autoload): la partida en curso. `client/Server.gd` (autoload): la conexión.
- `client/Game.gd`: la mesa (arrastrar piezas, turnos del rival), con `table/WrittenMove.gd`,
  `table/HighContrastView.gd` (el aspecto de alto contraste), `table/SchematicView.gd` (la vista esquemática: el tablero
  desde arriba, con los nossi en abanico) y `table/HeadSway.gd` (la cámara que se mueve alrededor del tablero con W, A, S
  y D y se acerca con la rueda).
- `client/UI.gd`: los paneles, con `ui/MoveEntry.gd`, `ui/GameOverDialog.gd` y `ui/DemoPanel.gd`.
- `client/BotPlayer.gd`: el bot local, una segunda conexión a la sala.
- `client/i18n/texts.csv`: los textos en inglés. La clave es el texto en español, tal como está en las escenas y en el
  código, donde va dentro de `tr()` (o `TranslationServer.translate()` en las funciones estáticas). Un texto nuevo o
  cambiado se toca también ahí; `tests/test_texts.gd` avisa si falta. `Settings.gd` elige el idioma.
- `tools/pieces`: las ciryar planas y el script (Blender y Godot) que les hace el chaflán; `sh tools/pieces/make.sh`
  regenera `client/units/cirya-w.mesh` y `cirya-b.mesh`.

## Las reglas están en tres sitios

El servidor (`server/internal/cirya`), el cliente (`client/core/Rules.gd`, más las comprobaciones de `Match.gd`) y el
tablero del bot (`client/core/BotBoard.gd`). Una regla nueva o cambiada se toca en los tres, y se añade un caso a
`server/internal/cirya/testdata/turns.json`, que comprueban los tres (`turns_test.go` y `client/tests/test_shared.gd`).
Si cambia lo que es legal, se regeneran las partidas del bot con `client/tests/dump_bot_games.gd`.

Las piezas falsas de los tests (`client/tests/fakes/Piece.gd`) tienen que comportarse como las de la escena
(`client/units/Unit.gd`): una hallacirya también está de pie (`block`), pero no es una tampa.

## Penpot y Godot

Las pantallas se diseñan en el archivo Cirya DS de Penpot; `tools/penpot` lleva lo que hay allí al cliente.

1. **Penpot es la fuente de verdad de los diseños** y Godot se adapta a él. Godot puede hacer algo distinto mientras
   se experimenta (las pantallas de torneo del organizador y del jugador están fusionadas en `client/tournament/`
   porque así se pidió), pero lo que se consolida se consolida primero en Penpot.
2. **Tokens, componentes y variantes donde aportan**: cuando algo se repite, tiene estados o da significado a un valor.
   No se hace un componente ni una variante porque sí.
3. **Primero Penpot, luego Godot**: una pantalla se monta y se revisa en Penpot, y después se ve funcionando en Godot.

## Godot

- El binario de Godot 4.8 va en la variable `GODOT`; en el PC de siempre es
  `/home/diacritica/Programs/godot/Godot_v4.8-stable_linux.x86_64`. Las plantillas de exportación tienen que ser las 4.8
  (en `~/.local/share/godot/export_templates/4.8.stable`, solo Linux x86_64 y web sin hilos). Godot 3.5.3 sigue al lado
  para la rama `fix/multiplayer`.
- Escritorio con Forward+; web y móvil con Compatibility (`rendering_method.web`/`.mobile`), que no tiene SDFGI, SSIL
  ni volumetría: lo que se añada a la escena se mira también en la exportación web.
- **Antes de lanzar Godot sin ventana, copia `client/project.godot`** y comprueba después que no ha cambiado: el editor
  a veces reescribe los autoloads.
- Los `*.import` de los assets y los `*.uid` de scripts y shaders se commitean; la carpeta `.godot/` no.
- **Solo espacios, nunca tabuladores**, en todo lo de `client/` (scripts, escenas, recursos y configuración): cuatro
  espacios por nivel, como el código de alrededor.
- **ENTER confirma en un campo de una línea** (`LineEdit`) que tenga un botón de confirmar o equivalente: pulsa ese
  botón, y solo cuando se puede pulsar (visible y activo). En el menú se conecta con `_submit_with(campo, botón)`. Los
  campos de varias líneas (`TextEdit`) y los que no tienen botón quedan como están.

## Tests

Desde `client/`, con `GODOT` apuntando al binario:

```sh
sh tests/run.sh   # tests unitarios (tests/test_*.gd) y pruebas smoke de la escena
sh tests/e2e.sh   # partidas completas contra el servidor real: unos minutos
```

Desde `server/`:

```sh
go test -race ./...
```

Las pruebas smoke y las e2e son lentas (sin GPU, cada smoke pasa de dos minutos), así que se pasa lo que toca el cambio:

| Cambio | Qué se pasa |
|---|---|
| Solo aspecto: colores, márgenes y fuentes en `.tscn`/`.tres`, constantes de color | `tests/run.gd` y una captura comparada con Penpot; ninguna smoke, salvo que cambien nombres o rutas de nodos que use un script |
| Lógica de un script de escena | `tests/run.gd` y la smoke de esa parte: `Game.gd`/`Match.gd` → `smoke_game`, `DemoPanel` → `smoke_demo`, `WrittenMove`/`MoveEntry` → `smoke_written`, las vistas → `smoke_view`, la regla de Henneth Annûn → `smoke_henneth`, `MainMenu` y el idioma → `smoke_menu` |
| Reglas (`client/core`, `server/internal/cirya`) | `tests/run.gd` y `go test -race ./...`, con su caso en `turns.json` |
| Protocolo, `Server.gd`, la parte en línea de `Match.gd`, el servidor | Todo lo anterior y `sh tests/e2e.sh` |

Una prueba suelta, desde `client/`:

```sh
$GODOT --headless --path . -s tests/run.gd -- --profile=tests
$GODOT --headless --path . -s tests/smoke_demo.gd -- --profile=tests
```

## Exportar

"Exporta" quiere decir los dos presets de `client/export_presets.cfg`, desde `client/`:

```sh
$GODOT --headless --path . --export-release "ciryatest" /media/DYSON/C/ciryav4.x86_64
$GODOT --headless --path . --export-release "HTML5" /media/DYSON/C/static/index.html
```

El servidor lo compila y lo despliega Pablo; si lo pide, se compila en `/media/DYSON/C/cirya-server`.

"Pushea cliente web" quiere decir subir la exportación web, y solo cuando Pablo lo dice:

```sh
rsync -av --delete --chmod=D755,F644 /media/DYSON/C/static/ core@cirya.me:static/
```

nginx sirve `~/static` en https://play.cirya.me y pasa al servidor (`127.0.0.1:3333`) las rutas `/check`, `/users`,
`/rooms`, `/tournaments` y `/archive`; el cliente web se conecta al mismo sitio del que se carga. El `--chmod` hace falta
porque nginx no lee los ficheros tal como salen de la exportación.
