@tool
extends Control

# A match of the bracket of a knockout: the player with Ninquë above, the one
# with Morqua below. It is the Bracket Match component of Cirya DS. Over, whoever
# goes on is in parchment with the diamond and whoever falls in grey; in play,
# it has an amber edge and the red dot; still to come, it waits for its
# players. A match over or in play answers the click, to review or watch its
# game, and lights up under the mouse as its Hover variant.

signal chosen

# The colours of the names: whoever goes on, whoever falls, the players of a
# match in play, and a place still to know or with nobody
const WINNER = Color(1, 0.921569, 0.780392)
const LOSER = Color(0.631373, 0.631373, 0.631373)
const PLAYING = Color(1, 1, 1)
const WAITING = Color(1, 0.921569, 0.780392, 0.4)

const STYLES = {
    "None": preload("res://tournament/styles/bracket_match.tres"),
    "Hover": preload("res://tournament/styles/bracket_match_hover.tres"),
}
const LIVE_STYLES = {
    "None": preload("res://tournament/styles/bracket_match_live.tres"),
    "Hover": preload("res://tournament/styles/bracket_match_live_hover.tres"),
}

@export_enum("Done", "Live", "Upcoming") var state: String = "Done": set = set_state
@export_enum("None", "Hover") var emphasis: String = "None": set = set_emphasis

# 1 when the player with Ninquë goes on, 2 for the one with Morqua, 0 for nobody
var winner = 1
# Whether the match has a game to open
var playable = true
# The names of its players, "" for a place still to know, or with nobody
var names = ["faro", "garza"]


func _ready():
    # Names of players are not translated
    $White/Name.set_message_translation(false)
    $Black/Name.set_message_translation(false)
    _show()
    if not Engine.is_editor_hint():
        connect("mouse_entered", Callable(self, "_hover").bind(true))
        connect("mouse_exited", Callable(self, "_hover").bind(false))


func set_state(value):
    state = value
    if is_inside_tree():
        _show()


func set_emphasis(value):
    emphasis = value
    if is_inside_tree():
        _show()


# The two players, "" for a place still to know, or with nobody once the
# match is over, and who goes on
func show_match(white, black, who_goes_on):
    winner = who_goes_on
    names = [white, black]
    _show()


func _show():
    var styles = LIVE_STYLES if state == "Live" else STYLES
    $Background.add_theme_stylebox_override("panel", styles[emphasis])
    for side in [1, 2]:
        var row = $White if side == 1 else $Black
        var label = row.get_node("Name")
        var empty = names[side - 1] == ""
        label.text = names[side - 1]
        if empty:
            label.text = tr("sin rival") if state == "Done" else tr("por decidir")
        var colour = PLAYING
        if empty:
            colour = WAITING
        elif state == "Done":
            colour = WINNER if winner == side else LOSER
        label.add_theme_color_override("font_color", colour)
        row.get_node("Mark").visible = state == "Done" and winner == side
    $White/Live.visible = state == "Live"
    mouse_default_cursor_shape = CURSOR_POINTING_HAND if _opens() else CURSOR_ARROW


func _opens():
    return playable and state != "Upcoming"


func _hover(on):
    if not _opens():
        return
    self.emphasis = "Hover" if on else "None"


func _gui_input(event):
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and _opens():
        emit_signal("chosen")
