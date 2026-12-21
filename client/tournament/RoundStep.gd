@tool
extends Control

# A round of the tournament on the line of rounds: played, in play or still to
# come, and marked when its pairings are the ones on show. It is the Round
# Step component of Cirya DS, in the DRAFT folder of Penpot. A round still to
# come has no pairings yet, so only the others answer the click.

signal pressed

# The colour of the number in each state
const DONE_NUMBER = Color(1, 0.788235, 0.490196)
const LIVE_NUMBER = Color(0, 0, 0)
const UPCOMING_NUMBER = Color(0.478431, 0.352941, 0.196078)

const STYLES = {
    "Done": preload("res://tournament/styles/round_done.tres"),
    "Live": preload("res://tournament/styles/round_live.tres"),
    "Upcoming": preload("res://tournament/styles/round_upcoming.tres"),
}

@export_enum("Done", "Live", "Upcoming") var state: String = "Done": set = set_state
@export var selected = false: set = set_selected
@export var number = 1: set = set_number


func _ready():
    _show()


func set_state(value):
    state = value
    if is_inside_tree():
        _show()


func set_selected(value):
    selected = value
    if is_inside_tree():
        _show()


func set_number(value):
    number = value
    if is_inside_tree():
        _show()


func _show():
    $Diamond.add_theme_stylebox_override("panel", STYLES[state])
    $Number.text = str(number)
    $Number.add_theme_color_override("font_color", {"Done": DONE_NUMBER, "Live": LIVE_NUMBER, "Upcoming": UPCOMING_NUMBER}[state])
    $Selected.visible = selected
    mouse_default_cursor_shape = CURSOR_ARROW if state == "Upcoming" else CURSOR_POINTING_HAND


func _gui_input(event):
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and state != "Upcoming":
        emit_signal("pressed")
