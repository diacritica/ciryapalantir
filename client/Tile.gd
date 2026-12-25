extends Area3D

# A square of the board. It lights up where the dragged pieces can go

# In the high contrast view the square is not filled: a frame of the strong
# colour (token color.sat.target) lies inside its lines, as wide as
# border.sat.target, so a piece over it is seen against the board. In pixels
# of Penpot, where a square is as wide as the step of the board
const HIGH_CONTRAST_TARGET = Color(0.784314, 0.294118, 0)
const HIGH_CONTRAST_TARGET_WIDTH = 6.0
const HIGH_CONTRAST_TARGET_INSET = 7.0
const FRAME = preload("res://table/target_frame.gdshader")
const SchematicView = preload("res://table/SchematicView.gd")

var row = 0
var column = 0

func show_highlight():
    visible = true

func hide_highlight():
    visible = false

# In the high contrast view the light is a plain frame, not the soft fill of
# the tavern. The step is the distance between the lines of the board
func set_high_contrast(on, step):
    var material = null

    if on:
        var outer = step / 2 - HIGH_CONTRAST_TARGET_INSET / SchematicView.PENPOT_UNIT
        material = ShaderMaterial.new()
        material.shader = FRAME
        material.set_shader_parameter("color", HIGH_CONTRAST_TARGET)
        material.set_shader_parameter("outer", outer)
        material.set_shader_parameter("inner", outer - HIGH_CONTRAST_TARGET_WIDTH / SchematicView.PENPOT_UNIT)

    $MeshInstance3D.material_override = material
