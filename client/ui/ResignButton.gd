extends Button

# The button to resign, under the moves and far from the buttons of the turn:
# grey, red under the mouse because it ends the game, and amber while its
# dialog is open (Resign Button in the Penpot design system). Its text and
# its flag are white, and take these colours as a whole

const NORMAL = Color(0.631373, 0.631373, 0.631373)
const HOVER = Color(0.94902, 0.329412, 0.270588)
const OPEN = Color(1, 0.788235, 0.490196)

var open = false: set = set_open
var hovered = false

func _ready():
    connect("mouse_entered", Callable(self, "_on_hover").bind(true))
    connect("mouse_exited", Callable(self, "_on_hover").bind(false))
    _show()

func set_open(value):
    open = value
    _show()

func _on_hover(value):
    hovered = value
    _show()

func _show():
    if open:
        modulate = OPEN
    elif hovered:
        modulate = HOVER
    else:
        modulate = NORMAL
