@tool
extends MarginContainer

# One of the tabs over a panel, with the short bar under the one on show, as
# the rounds have. It is the Tab component of Cirya DS, in the DRAFT folder of
# Penpot.

signal pressed

# The colour of the words, on show or not, and of the bar
const SELECTED_TEXT = Color(1, 0.788235, 0.490196)
const OTHER_TEXT = Color(0.631373, 0.631373, 0.631373)

@export var selected = true: set = set_selected
@export var text = "Cruces": set = set_text


func _ready():
    _show()


func set_selected(value):
    selected = value
    if is_inside_tree():
        _show()


func set_text(value):
    text = value
    if is_inside_tree():
        _show()


func _show():
    $Box/Label.text = text
    $Box/Label.add_theme_color_override("font_color", SELECTED_TEXT if selected else OTHER_TEXT)
    # The bar keeps its place when it is not shown, so the tabs do not move
    $Box/Bar.self_modulate.a = 1.0 if selected else 0.0
    mouse_default_cursor_shape = CURSOR_ARROW if selected else CURSOR_POINTING_HAND


func _gui_input(event):
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and not selected:
        emit_signal("pressed")
