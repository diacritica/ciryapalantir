extends Node

# The panels of UI in the demo. The demo is not a game, but it is shown to
# others, as on a stream: the panels of the players stay, narrow, with no
# names and no turn; the moves say it is the demo, and the logo and the link
# to play stay, with no code. Under the moves there is the door to replay a
# list, which grows the moves back to follow it. UI adds it in the demo

# A list of turns to replay, from the start or on the board as it is, with
# the player of its first turn; and the end of the replay
signal replay_requested(turns, clean, first_player)
signal replay_stopped

# Seconds the help of the demo stays, so it does not get in the way after
const DEMO_HELP_TIME = 10.0
# Width of the panels on the left, with no names of players: as in a game, as
# Penpot has them, so the row of the view fits as well
const DEMO_WIDTH = 320
# Room in the moves for one line under the title, and in the panel of the
# logo for the link to play
const DEMO_MOVES_HEIGHT = 110
const DEMO_CODE_HEIGHT = 150
const INSERT_TEXT = "Insertar movimientos"
const STOP_TEXT = "Terminar la reproducción"
const REPLAY_KEYS = "→ avanza, ← retrocede"
const DEMO_HELP = "Demo: mueve cualquier pieza a cualquier sat. Fuera del tablero vuelve a su bandeja. Con R se levanta una tampa"
const INSERT_HOVER = Color(1, 1, 1)
# The list of moves to paste, as the Text Area of Demo — Insertar movimientos
const LIST_SIZE = Vector2(556, 300)

const Notation = preload("res://core/Notation.gd")
const Dialog = preload("res://ui/Dialog.gd")
const DialogScene = preload("res://ui/Dialog.tscn")

@onready var Match = get_node("/root/Match")
@onready var ui = get_parent()

# The size of the moves before they are made short, to grow them back for
# a replay, and whether one is on the board
var moves_bottom = 0
var moves_right = 0
var replaying = false

func _ready():
    _dress()
    ui.help(tr(DEMO_HELP))
    get_tree().create_timer(DEMO_HELP_TIME).connect("timeout", Callable(self, "_end_help"))

# Unless a replay says something else by then
func _end_help():
    if ui.get_node("HelpPanel/AdviceLavel").text == tr(DEMO_HELP):
        ui.help("")

func _dress():
    for panel in [ui.get_node("WhiteTurn"), ui.get_node("BlackTurn")]:
        panel.offset_right = panel.offset_left + DEMO_WIDTH
        panel.add_theme_stylebox_override("panel", ui.inactive_style)
        panel.get_node("User").hide()
        panel.get_node("CurrentTurn").hide()
        var label = panel.get_node("Label")
        var width = label.offset_right - label.offset_left
        label.offset_left = panel.get_node("User").offset_left
        label.offset_right = label.offset_left + width

    var moves = ui.get_node("Moves")
    var title = moves.get_node("Title")
    var text = moves.get_node("MovesText")
    moves_bottom = moves.offset_bottom
    moves_right = moves.offset_right
    _make_moves_short()
    text.hide()

    var demo = Label.new()
    demo.name = "DemoText"
    demo.text = tr("Modo Demo")
    demo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    demo.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    demo.add_theme_font_override("font", text.get_theme_font("font"))
    demo.add_theme_font_size_override("font_size", text.get_theme_font_size("font_size"))
    demo.add_theme_color_override("font_color", text.get_theme_color("font_readonly_color"))
    moves.add_child(demo)
    demo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    demo.offset_top = title.offset_bottom
    demo.offset_bottom = -DEMO_MOVES_HEIGHT / 2

    var insert = Button.new()
    insert.name = "Insert"
    insert.text = tr(INSERT_TEXT)
    insert.flat = true
    insert.focus_mode = Control.FOCUS_NONE
    insert.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    var handle = ui.get_node("MoveEntry/Handle")
    insert.add_theme_stylebox_override("normal", handle.get_theme_stylebox("normal"))
    insert.add_theme_font_override("font", handle.get_node("Label").get_theme_font("font"))
    insert.add_theme_font_size_override("font_size", handle.get_node("Label").get_theme_font_size("font_size"))
    insert.add_theme_color_override("font_color", ui.TEXT_ACCENT)
    insert.add_theme_color_override("font_hover_color", INSERT_HOVER)
    moves.add_child(insert)
    insert.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
    insert.offset_top = -DEMO_MOVES_HEIGHT / 2
    insert.offset_bottom = -8
    insert.pressed.connect(_on_insert_pressed)

    var code = ui.get_node("CodePanel")
    code.get_node("CodeText").hide()
    code.get_node("ShareText/Label").text = tr("Juega en")
    code.offset_bottom = code.offset_top + DEMO_CODE_HEIGHT

func _make_moves_short():
    var moves = ui.get_node("Moves")
    var title = moves.get_node("Title")
    moves.offset_bottom = moves.offset_top + title.offset_bottom + DEMO_MOVES_HEIGHT
    moves.offset_right = moves.offset_left + DEMO_WIDTH
    title.offset_right = DEMO_WIDTH - title.offset_left

# Replaying a list: it is pasted and checked, then the board is cleaned or
# kept as it is, and when it is kept and the list starts with a placement,
# which says nothing of its colour, the player of the first turn is asked
func _on_insert_pressed():
    if replaying:
        emit_signal("replay_stopped")
        _end_replay()
    else:
        _ask_for_list()

func _ask_for_list():
    var dialog = _dialog("InsertMoves")
    dialog.set_body(tr("Pega la lista de movimientos, como se copia de una partida (1. c3, 2. a1…)"))
    var list = TextEdit.new()
    list.name = "List"
    list.custom_minimum_size = LIST_SIZE
    dialog.add_content(list)
    dialog.set_actions([["Cancel", tr("Cancelar"), Dialog.GHOST], ["GoOn", tr("Seguir"), Dialog.PRIMARY]])
    # The list is checked first, and the dialog stays while it is wrong
    dialog.stays = ["GoOn"]
    dialog.connect("answered", Callable(self, "_on_list_answered").bind(dialog))
    ui.add_child(dialog)
    list.grab_focus()

func _on_list_answered(action, dialog):
    if action != "GoOn":
        return

    var parsed = Notation.parse_list(dialog.find_child("List", true, false).text)

    if parsed.error:
        dialog.set_error(parsed.error)
        return

    dialog.close()
    _ask_how(parsed.turns)

func _ask_how(turns):
    var dialog = _dialog("HowToPlay")
    dialog.set_question(tr("%d jugadas. ¿Cómo se juegan?") % turns.size())
    dialog.set_body(tr("Limpiar el tablero: todas las piezas vuelven a su bandeja y se juega desde la apertura.") + "\n" + tr("Respetar el tablero: se juega sobre la posición que hay ahora."))
    dialog.set_actions([["Cancel", tr("Cancelar"), Dialog.GHOST], ["Keep", tr("Respetar el tablero"), Dialog.GHOST], ["Clean", tr("Limpiar el tablero"), Dialog.PRIMARY]])
    dialog.connect("answered", Callable(self, "_on_how_answered").bind(turns))
    ui.add_child(dialog)

func _on_how_answered(action, turns):
    match action:
        "Clean":
            emit_signal("replay_requested", turns, true, 1)
        "Keep":
            _keep_the_board(turns)

func _keep_the_board(turns):
    var first = Notation.parse(turns[0])
    var owner = Match.board.owner(first.from) if first.has("from") and _on_board(first.from) else 0

    if owner != 0:
        emit_signal("replay_requested", turns, false, owner)
        return

    var dialog = _dialog("WhoStarts")
    dialog.set_question(tr("¿Quién hace la primera jugada, %s?") % turns[0])
    dialog.set_actions([["Cancel", tr("Cancelar"), Dialog.GHOST], ["Black", tr("Morqua (negras)"), Dialog.GHOST], ["White", tr("Ninquë (blancas)"), Dialog.PRIMARY]])
    dialog.connect("answered", Callable(self, "_on_who_answered").bind(turns))
    ui.add_child(dialog)

func _on_who_answered(action, turns):
    if action != "Cancel":
        emit_signal("replay_requested", turns, false, 1 if action == "White" else 2)

func _on_board(square):
    return square.x >= 0 and square.y >= 0 and square.x < Match.board.size() and square.y < Match.board.size()

# The dialogs of the replay, as Demo — Insertar movimientos in Penpot: they
# go on UI, over everything, and Escape cancels them
func _dialog(name):
    var dialog = DialogScene.instantiate()
    dialog.name = name
    dialog.set_title(tr(INSERT_TEXT))
    dialog.cancel = "Cancel"
    return dialog

# The list grows the moves back, with the last turn played marked and the
# one that cannot be played, if any, at its end
func show_replay(index, replay):
    replaying = true
    var moves = ui.get_node("Moves")
    var text = moves.get_node("MovesText")
    moves.offset_bottom = moves_bottom
    moves.offset_right = moves_right
    moves.get_node("Title").offset_right = moves_right - moves.offset_left - moves.get_node("Title").offset_left
    moves.get_node("DemoText").hide()
    moves.get_node("Insert").text = tr(STOP_TEXT)
    text.show()
    text.focus_mode = Control.FOCUS_NONE
    text.offset_bottom = -DEMO_MOVES_HEIGHT / 2

    var lines = []
    var shown = replay.turns.size() if replay.wrong < 0 else replay.wrong + 1

    for i in range(shown):
        lines.append("%d. %s%s" % [i + 1, replay.turns[i], "  " + tr("← no cabe") if i == replay.wrong else ""])

    text.text = "\n".join(PackedStringArray(lines))
    text.deselect()

    if index > 0:
        text.select(index - 1, 0, index - 1, lines[index - 1].length())
        text.set_caret_line(index - 1)
        text.center_viewport_to_caret()

    var where = tr("Jugada %d de %d") % [index, replay.playable()] if index > 0 else tr("%d jugadas") % replay.playable()

    if index == replay.playable() and replay.wrong >= 0:
        ui.help(tr("La jugada %d, %s, no cabe: %s") % [replay.wrong + 1, replay.turns[replay.wrong], replay.error])
    else:
        ui.help("%s · %s" % [where, tr(REPLAY_KEYS)])

func _end_replay():
    replaying = false
    var moves = ui.get_node("Moves")
    _make_moves_short()
    moves.get_node("MovesText").hide()
    moves.get_node("DemoText").show()
    moves.get_node("Insert").text = tr(INSERT_TEXT)
    ui.help("")
