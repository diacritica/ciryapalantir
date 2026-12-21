extends Panel

# A player of the final, the Side Card of Cirya DS in its states Seated and
# Champion: the art and the icon of its side, the side, the name and, for the
# one who won, how it won, with a golden edge.

const ART = {
    "Ninquë": preload("res://assets/interface/tree-hallacirya.jpg"),
    "Morqua": preload("res://assets/interface/horse-hallacirya.jpg"),
}
const ICONS = {
    "Ninquë": preload("res://assets/interface/white-icon.png"),
    "Morqua": preload("res://assets/interface/black-icon.png"),
}
const STYLES = {
    false: preload("res://tournament/styles/finalist.tres"),
    true: preload("res://tournament/styles/finalist_champion.tres"),
}
# The height of the card, and of the one with the line of how it won
const HEIGHTS = {false: 250, true: 290}


func _ready():
    # Names of players are not translated
    $Name.set_message_translation(false)


# Its side, Ninquë or Morqua, its name, whether it won the final and how, ""
# while that is not known
func show_finalist(side, name, champion, won_by):
    $Image.texture = ART[side]
    $Icon.texture = ICONS[side]
    $Side.text = side
    $Name.text = name
    $Condition.text = won_by
    $Condition.visible = champion and won_by != ""
    add_theme_stylebox_override("panel", STYLES[champion])
    custom_minimum_size.y = HEIGHTS[champion]
    size.y = HEIGHTS[champion]
