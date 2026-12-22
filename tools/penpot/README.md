# De Penpot al juego

`sync.py` trae al cliente lo que se ve de los componentes de Cirya DS (fichero `585a0d18-a204-8154-8009-19816b5ebe77`, en
design.penpot.dev).

## Cómo se hace

1. Con el fichero abierto en Penpot y su MCP conectado, se ejecuta `export.js` con `execute_code`. Solo lee. El resultado es
   grande y Claude Code lo deja en un fichero.
2. `python3 tools/penpot/sync.py read FICHERO` lo guarda en `design.json` y dice qué ha cambiado en Penpot.
3. `python3 tools/penpot/sync.py` escribe los cambios en las escenas, los estilos, los iconos y los scripts. Con `--check` solo
   dice qué es distinto.
4. Se exporta como siempre: Godot importa los dibujos nuevos al exportar.

Al final `sync.py` dice lo que no ha podido seguir ("Not followed"): es lo que no se verá en el juego.

## Qué llega a Godot

Los colores, los bordes y su grosor, las esquinas, el tamaño de letra y, en los diálogos, las sombras, los degradados y el alto y el
margen de los botones. Da igual si cambia el valor de un token, el token de una capa o un color puesto a mano.

No llegan:

- Las posiciones, los tamaños y los textos, que están en las escenas.
- Las imágenes y el dibujo de los iconos; su color sí.
- Otra familia de letra: avisa, y se cambia a mano.
- Lo que se cambia en una copia de Pantallas y no en su componente: avisa.
- Un degradado que no sea de arriba abajo: avisa, y lo dibuja como si lo fuera.

## Detalles

- `map.txt` dice dónde va cada capa. Un componente nuevo se añade ahí; mientras falte, `sync.py` avisa.
- `map.txt` usa los nombres de Godot 4 (`theme_override_colors/font_hover_color`) y `sync.py` escribe sus formatos. Godot 4
  guarda el tamaño de letra en cada nodo, no en la fuente: el de una fuente del torneo (`tournament/type/*.tres`) va a cada
  nodo de las escenas que la usa, y a las constantes de los scripts que crean esos nodos. Un texto sin tamaño propio recibe
  uno si el de Penpot no es el del tema.
- Cada componente tiene su estilo en `client/assets/interface/`, aunque hoy algunos se vean iguales, porque en Penpot cambian por
  separado. Los estados presionado y con el ratón encima comparten estilo: si dejan de ser iguales, avisa. Los botones de los diálogos
  tienen uno para cada estado.
- La barra de la lista (`dialog-scroll*.svg`) la dibuja `sync.py` entera. Los `dialog-window.svg` y `dialog-button*.svg` solo visten
  la ventana de Godot para elegir una imagen, y ya no vienen de Penpot: los diálogos del juego son `ui/Dialog.tscn`
  ([client/doc/penpot-dialogos.md](../../client/doc/penpot-dialogos.md)).
- `Button` en `Theme.tres` es el botón de la ventana para elegir una imagen. Cualquier otro botón lleva sus estilos, y los planos, `flat_button.tres`.
- `Panel` con degradado (Fade=Yes: los paneles del menú, de los movimientos y del código) lleva los colores a mano en Penpot, que no
  admite tokens en un degradado: no cambia con `color.surface.panel` ni con `color.border.subtle`.

## El inventario de penpot-sync

`penpot-sync/penpot-sync.html` es el inventario del skill `penpot-sync` del Penpot AI Kit: cada componente de Penpot con su sitio en
el cliente. El escáner del skill no lee Godot, así que el lado del código lo escribe `inventory.py` a partir de `map.txt`:

1. `scripts/exportPenpotComponents.js` del skill, con `execute_code`; su resultado va a `penpot-sync/penpot-components.cirya-ds.json`.
2. `python3 tools/penpot/inventory.py penpot-sync/penpot-components.cirya-ds.json penpot-sync/code-inventory.json`.
3. `node <skill>/tools/build-sync.mjs --penpot penpot-sync/penpot-components.cirya-ds.json --code penpot-sync/code-inventory.json
   --config penpot-sync/penpot-sync.config.json --theme penpot-sync/penpot-sync.theme.json --out-html penpot-sync/penpot-sync.html
   --name "Cirya DS"`.

Las decisiones (lo que se queda solo en Penpot y por qué) están en `penpot-sync/penpot-sync.config.json`.
