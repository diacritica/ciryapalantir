extends Control

# Every dialog of the game, as Dialog Window in Penpot (Partida — Salir,
# Partida — Fin de la partida, Demo — Insertar movimientos…): a veil over the
# screen and, on the window, a title on its ribbon, the question, the result,
# a few words more, what the dialog asks to fill in, the error of what was
# filled in, and the answers in a row. What has no text does not show.
#
# The answers go from left to right: ghost ones, a red one for what cannot be
# undone, and at most one primary, with its ribbons, which has the focus so
# Enter gives it. Each answer tells its name with "answered" and closes the
# dialog, unless it is in "stays"; Escape gives the answer named in "cancel",
# and with none the dialog leaves Escape to what is behind it. A dialog that
# is not "blocking" lets the mouse through its veil, so what is behind it can
# still be scrolled.

signal answered(action)

enum {GHOST, DANGER, PRIMARY}
const TEMPLATES = {GHOST: "Ghost", DANGER: "Danger", PRIMARY: "Primary"}
# The narrowest a ribbon of the title is, and what it has to spare on each
# side of its text
const TITLE_WIDTH = 290
const TITLE_SPARE = 75
# What a ghost answer has to spare around its text when the row has more than
# two, and so the answers cannot all have the width of the primary
const GHOST_SPARE = 50

var cancel = ""
var stays = []
var blocking = true: set = set_blocking

func _ready():
    var primary = _primary()

    if primary:
        primary.grab_focus()

func set_title(text):
    var label = $Window/Box/Title/Label
    label.text = text
    var width = text_width(label) + 2 * TITLE_SPARE
    $Window/Box/Title.custom_minimum_size.x = max(TITLE_WIDTH, width)

func set_question(text):
    _set_text($Window/Box/Question, text)

func set_result(text):
    _set_text($Window/Box/Result, text)

func set_body(text):
    _set_text($Window/Box/Body, text)

func set_error(text):
    _set_text($Window/Box/Error, text)

# What the dialog asks to fill in, between its words and its answers
func add_content(node):
    $Window/Box/Content.add_child(node)
    $Window/Box/Content.show()

# The answers, as [name, text, kind] from left to right, in place of the ones
# there were
func set_actions(actions):
    var row = $Window/Box/Actions/Row

    for button in row.get_children():
        row.remove_child(button)
        button.queue_free()

    for action in actions:
        var button = get_node("Templates/" + TEMPLATES[action[2]]).duplicate()
        button.name = action[0]
        button.text = action[1]
        button.pressed.connect(answer.bind(action[0]))
        row.add_child(button)

        if action[2] != PRIMARY and actions.size() > 2:
            var width = text_width(button) + GHOST_SPARE
            button.custom_minimum_size.x = width

    $Window/Box/Actions.visible = !actions.is_empty()

    if is_inside_tree() and _primary():
        _primary().grab_focus()

func get_action(name):
    return $Window/Box/Actions/Row.get_node_or_null(name)

# What it says, the way it reads, for the tests and for whoever looks
# How wide the text of a label or a button is drawn, in its font and size
static func text_width(control):
    return control.get_theme_font("font").get_string_size(control.text, HORIZONTAL_ALIGNMENT_LEFT, -1, control.get_theme_font_size("font_size")).x

func get_text():
    var lines = []

    for label in [$Window/Box/Question, $Window/Box/Result, $Window/Box/Body]:
        if label.visible:
            lines.append(label.text)

    return "\n".join(PackedStringArray(lines))

func set_blocking(value):
    blocking = value
    $Veil.mouse_filter = MOUSE_FILTER_STOP if blocking else MOUSE_FILTER_IGNORE

func answer(action):
    if is_queued_for_deletion():
        return

    emit_signal("answered", action)

    if !stays.has(action):
        close()

func close():
    queue_free()

func _unhandled_input(event):
    if cancel != "" and event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        answer(cancel)

func _set_text(label, text):
    label.text = text
    label.visible = text != ""

func _primary():
    for button in $Window/Box/Actions/Row.get_children():
        if button.has_node("RibbonLeft"):
            return button
