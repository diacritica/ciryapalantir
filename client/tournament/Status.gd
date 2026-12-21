@tool
extends HBoxContainer

# The state of a game of the tournament: in play, over, or still to start. It
# is the Status component of Cirya DS, in the DRAFT folder of Penpot, and
# sync.py writes its colours from there, as map.txt says.

# The colour of the words in each state
const LIVE_TEXT = Color(1, 1, 1)
const DONE_TEXT = Color(0.631373, 0.631373, 0.631373)
const WAITING_TEXT = Color(1, 0.921569, 0.780392, 0.4)
# The edge of the empty dot of a game still to start
const WAITING_DOT_EDGE = 1

const WORDS = {"Live": "En juego", "Done": "Terminada", "Waiting": "Por empezar"}
const DOTS = {
    "Live": preload("res://tournament/styles/status_live_dot.tres"),
    "Done": preload("res://tournament/styles/status_done_dot.tres"),
    "Waiting": preload("res://tournament/styles/status_waiting_dot.tres"),
}

@export_enum("Live", "Done", "Waiting") var state: String = "Live": set = set_state


func _ready():
    _show()


func set_state(value):
    state = value
    if is_inside_tree():
        _show()


func _show():
    var dot = DOTS[state]
    if state == "Waiting":
        dot.set_border_width_all(WAITING_DOT_EDGE)
    $Dot.add_theme_stylebox_override("panel", dot)
    $Label.text = tr(WORDS[state])
    $Label.add_theme_color_override("font_color", {"Live": LIVE_TEXT, "Done": DONE_TEXT, "Waiting": WAITING_TEXT}[state])
