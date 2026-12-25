@tool
extends Node3D

# The tray of a player with the pieces still to place. Each row of the layout
# lists its stacks: the number of ciryar in each one, or -1 for a hallacirya

const TRAYS = {
    5: ["res://assets/tray/tray-5x5.tscn", [[3, 3, 3, -1], [3, 3, 3, 3]]],
    6: ["res://assets/tray/tray-6x6.tscn", [[3, 3, -1, -1], [3, 3, 3, 3], [3, 3, 3, 3]]],
    7: ["res://assets/tray/tray-7x7.tscn", [[3, 3, 3, 3, -1], [3, 3, 3, 3, 3], [3, 3, 3, 4, -1]]],
}
const HALLACIRYA = -1
const TRAY_SHADER = preload("res://assets/tray/Tray.gdshader")

# The pieces start resting on the floor of the tray, measured, so that none
# of them falls when the game begins or when one goes back to its place
const FIRST_STACK = Vector3(2, 0.143, -4)
const ROW_OFFSET = -2.5
const STACK_OFFSET = 2.2
const PIECE_HEIGHT = 0.27

@export var traysize: int = 5
@export var colour: String = "W"
# "B" for the basic pieces. The VIP ones are not finished: CiryaLV.tscn does not exist
@export var style: String = "B"

var white = true

func _ready():
    white = colour == "W"
    var tray = load(TRAYS[traysize][0]).instantiate()
    _tame_highlights(tray)
    add_child(tray)

    for row in range(TRAYS[traysize][1].size()):
        var stacks = TRAYS[traysize][1][row]

        for column in range(stacks.size()):
            var base = FIRST_STACK + Vector3(ROW_OFFSET * row, 0, STACK_OFFSET * column)

            if stacks[column] == HALLACIRYA:
                var hallacirya = _new_piece(true)
                hallacirya.position = base + Vector3(randf_range(-0.002, 0.002), -hallacirya.get_bottom(), randf_range(-0.02, 0.02))
                hallacirya.rotation.y = 110
                add_child(hallacirya)
                continue

            for level in range(stacks[column]):
                var cirya = _new_piece(false)
                cirya.position = base + Vector3(randf_range(-0.002, 0.002), PIECE_HEIGHT * level - cirya.get_bottom(), randf_range(-0.02, 0.02))
                cirya.rotation.y = randi() % 5 + 1
                add_child(cirya)

# The bronze of the tray is almost a mirror: a light makes on it a small spot
# that burns to white. Tray.gdshader draws the same material, with that spot
# squeezed into a soft glow
func _tame_highlights(node):
    if node is MeshInstance3D:
        for surface in node.mesh.get_surface_count():
            var bronze = node.get_active_material(surface)

            if bronze is StandardMaterial3D:
                var tamed = ShaderMaterial.new()
                tamed.shader = TRAY_SHADER
                tamed.set_shader_parameter("albedo_texture", bronze.albedo_texture)
                tamed.set_shader_parameter("normal_texture", bronze.normal_texture)
                tamed.set_shader_parameter("metal_roughness_texture", bronze.roughness_texture)
                node.set_surface_override_material(surface, tamed)

    for child in node.get_children():
        _tame_highlights(child)

func _new_piece(hallacirya):
    var scene

    if style != "B":
        scene = "res://HallaciryaLV.tscn" if hallacirya else "res://CiryaLV.tscn"
    elif hallacirya:
        scene = "res://units/light-hallacirya-tree.tscn" if white else "res://units/hallacirya-b-basic.tscn"
    else:
        scene = "res://units/cirya-w-basic.tscn" if white else "res://units/cirya-b-basic.tscn"

    var piece = load(scene).instantiate()
    piece.player = 1 if white else 2
    piece.fleet = self
    return piece
