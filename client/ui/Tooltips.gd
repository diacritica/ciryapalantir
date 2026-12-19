extends Node

# Breaks the long tooltips of a scene into lines, as the Tooltip component of
# Cirya DS: a panel 380 wide, its text inside the panel's margins. Godot 3
# shows a tooltip in a single line however long, so each one is broken here
# once translated, and again when the language changes. The look of the panel
# and of its text is in Theme.tres.

const STYLE = preload("res://ui/styles/tooltip.tres")
const FONT = preload("res://tournament/type/label_tag.tres")
const WIDTH = 380

# Each control with a tooltip, and the text of its tooltip as the scene has it
var tooltips = {}

func _ready():
    _find(owner if owner else get_parent())
    _break_all()

func _notification(what):
    if what == NOTIFICATION_TRANSLATION_CHANGED and is_inside_tree():
        _break_all()

func _find(node):
    if node is Control and node.hint_tooltip:
        tooltips[node] = node.hint_tooltip
    for child in node.get_children():
        _find(child)

func _break_all():
    for control in tooltips:
        if is_instance_valid(control):
            control.hint_tooltip = lines(tr(tooltips[control]))

# The words of a text in lines that fit in the panel
static func lines(text):
    var room = WIDTH - STYLE.content_margin_left - STYLE.content_margin_right
    var result = []
    var line = ""
    for word in text.split(" "):
        var longer = word if line == "" else line + " " + word
        if line != "" and FONT.get_string_size(longer).x > room:
            result.append(line)
            line = word
        else:
            line = longer
    result.append(line)
    return PoolStringArray(result).join("\n")
