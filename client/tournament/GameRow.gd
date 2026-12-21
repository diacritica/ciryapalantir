@tool
extends Control

# A past game of the player: the round, the side played, the opponent and the
# result, with the button to see it again. It is the Game Row component of
# Cirya DS, in the DRAFT folder of Penpot.

signal chosen

# The colour of the word of the result
const WIN = Color(1, 0.788235, 0.490196)
const DRAW = Color(1, 0.921569, 0.780392)
const LOSS = Color(0.631373, 0.631373, 0.631373)

const WORDS = {"Win": "Ganada", "Draw": "Tablas", "Loss": "Perdida"}
const ICONS = {
    "Ninquë": preload("res://assets/interface/white-icon.png"),
    "Morqua": preload("res://assets/interface/black-icon.png"),
}

@export_enum("Win", "Draw", "Loss") var result: String = "Win": set = set_result


func _ready():
    _show()
    if not Engine.is_editor_hint():
        $Cells/Action/Button.connect("pressed", Callable(self, "emit_signal").bind("chosen"))


func set_result(value):
    result = value
    if is_inside_tree():
        _show()


# The round, the side the player had, the opponent and the score, Ninquë first
func show_game(round_number, side, opponent, score):
    $Cells/Round.text = "R%d" % round_number
    $Cells/Opponent/Icon.texture = ICONS[side]
    $Cells/Opponent/Name.text = opponent
    $Cells/Result/Score.text = score


func _show():
    $Cells/Result/Word.text = tr(WORDS[result])
    $Cells/Result/Word.add_theme_color_override("font_color", {"Win": WIN, "Draw": DRAW, "Loss": LOSS}[result])
