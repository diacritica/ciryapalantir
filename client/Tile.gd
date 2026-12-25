extends Area3D

# A square of the board. It lights up where the dragged pieces can go

# The strong colour of the high contrast view, as the outline of a piece taken
const HIGH_CONTRAST_HIGHLIGHT = Color(1, 0.42, 0)

var row = 0
var column = 0

func show_highlight():
    visible = true

func hide_highlight():
    visible = false

# In the high contrast view the light is strong and plain, not the soft one of
# the tavern
func set_high_contrast(on):
    var material = null

    if on:
        material = StandardMaterial3D.new()
        material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        material.albedo_color = HIGH_CONTRAST_HIGHLIGHT

    $MeshInstance3D.material_override = material
