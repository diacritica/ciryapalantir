@tool
extends Control

# A player in the standings: the place, the name, the points and the
# Buchholz, the sum of the points of the opponents that breaks the ties. It is
# the Standing Row component of Cirya DS, in the DRAFT folder of Penpot, and
# Mine marks the player who looks at them.

@export_enum("None", "Mine") var emphasis: String = "None": set = set_emphasis

const STYLES = {
    "None": preload("res://tournament/styles/standing_row.tres"),
    "Mine": preload("res://tournament/styles/standing_row_mine.tres"),
}


func _ready():
    _show()


func set_emphasis(value):
    emphasis = value
    if is_inside_tree():
        _show()


func show_player(rank, name, points, tiebreak):
    $Cells/Rank.text = str(rank)
    $Cells/Name.text = name
    $Cells/Points.text = points
    $Cells/Tiebreak.text = tiebreak


func _show():
    $Background.add_theme_stylebox_override("panel", STYLES[emphasis])
    $Mine.visible = emphasis == "Mine"
