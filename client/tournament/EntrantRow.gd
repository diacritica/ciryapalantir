@tool
extends Control

# A player in the lobby of a tournament: the order in which they came and
# their name. It is the Entrant Row component of Cirya DS, in the DRAFT folder
# of Penpot: Mine marks the player who looks at the lobby, and Removable shows
# to the organizer the action to take someone out before the tournament starts.

signal removed

@export_enum("None", "Mine") var emphasis: String = "None": set = set_emphasis
@export var removable: bool = false: set = set_removable

const STYLES = {
    "None": preload("res://tournament/styles/standing_row.tres"),
    "Mine": preload("res://tournament/styles/standing_row_mine.tres"),
}


func _ready():
    _show()
    if not Engine.is_editor_hint():
        $Cells/Action/Remove.connect("pressed", Callable(self, "emit_signal").bind("removed"))


func set_emphasis(value):
    emphasis = value
    if is_inside_tree():
        _show()


func set_removable(value):
    removable = value
    if is_inside_tree():
        _show()


func show_player(rank, name):
    $Cells/Rank.text = str(rank)
    $Cells/Name.text = name


func _show():
    $Background.add_theme_stylebox_override("panel", STYLES[emphasis])
    $Mine.visible = emphasis == "Mine"
    $Cells/Action/Remove.visible = removable
