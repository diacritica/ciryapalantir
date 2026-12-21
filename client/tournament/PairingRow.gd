@tool
extends Control

# A game of a round as the pairings show it: the table, the player with Ninquë
# and the one with Morqua, each with the points they brought to the round, the
# result or the state of the game, and what can be done with it. It is the
# Pairing Row component of Cirya DS, in the DRAFT folder of Penpot. The whole
# row answers the click, and lights up under the mouse as its Hover variant.

signal chosen

# The colour of the result, still to come or known
const RESULT_PENDING = Color(0.478431, 0.352941, 0.196078)
const RESULT_OVER = Color(1, 1, 1)

const ACTIONS = {"Live": "Observar", "Done": "Repetir", "Waiting": ""}
const STYLES = {
    "None": preload("res://tournament/styles/pairing_row.tres"),
    "Hover": preload("res://tournament/styles/pairing_row_active.tres"),
    "Mine": preload("res://tournament/styles/pairing_row_active.tres"),
}

@export_enum("Live", "Done", "Waiting") var state: String = "Live": set = set_state
@export_enum("None", "Hover", "Mine") var emphasis: String = "None": set = set_emphasis


func _ready():
    _show()
    if not Engine.is_editor_hint():
        connect("mouse_entered", Callable(self, "_hover").bind(true))
        connect("mouse_exited", Callable(self, "_hover").bind(false))
        $Cells/Action/Button.connect("pressed", Callable(self, "_choose"))


func set_state(value):
    state = value
    if is_inside_tree():
        _show()


func set_emphasis(value):
    emphasis = value
    if is_inside_tree():
        _show()


# The game: its table, the two players with their points, and the result, or
# the moves played while it goes on
func show_game(table, white, white_points, black, black_points, result, moves):
    $Cells/Table.text = str(table)
    $Cells/White/Name.text = white
    $Cells/White/Points.text = white_points
    $Cells/Black/Name.text = black
    $Cells/Black/Points.text = black_points
    $Cells/Result.text = result if state == "Done" else "–"
    $Cells/Status/Box/Moves.text = tr("jugada %d") % moves if moves else ""


# Another word for the action, as Volver for the game of the player
func name_action(text):
    $Cells/Action/Button.text = text


func _show():
    $Background.add_theme_stylebox_override("panel", STYLES[emphasis])
    $Mine.visible = emphasis == "Mine"
    $Cells/Status/Box/Status.state = state
    $Cells/Status/Box/Moves.visible = state == "Live"
    $Cells/Result.add_theme_color_override("font_color", RESULT_OVER if state == "Done" else RESULT_PENDING)
    $Cells/Action/Button.visible = state != "Waiting"
    $Cells/Action/Button.text = tr(ACTIONS[state])
    mouse_default_cursor_shape = CURSOR_ARROW if state == "Waiting" else CURSOR_POINTING_HAND


# The button of the action takes the mouse from the row, which stays lit
# while the mouse is anywhere on it
func _hover(on):
    if emphasis != "None" or state == "Waiting":
        return
    if not on and get_global_rect().has_point(get_global_mouse_position()):
        return
    $Background.add_theme_stylebox_override("panel", STYLES["Hover" if on else "None"])


func _gui_input(event):
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
        _choose()


func _choose():
    if state != "Waiting":
        emit_signal("chosen")
