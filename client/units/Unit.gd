extends RigidBody3D

# A cirya or a hallacirya. A cirya standing up (block) is a tampa

@onready var Match = get_node("/root/Match")

@export var block: bool = false
@export_enum("CIRYA", "HALLACIRYA") var type: String = "CIRYA"
@export var player: int = 0

var fleet = null
# The wooden material of the piece: a shallow copy of the one of its kind, so
# every piece has its own grain but the big textures stay shared, as in the
# copies of the glow and the fade. A deep copy for every piece fills the
# memory of the GPU
var story_material = null
var glowing = false
var faded = false
var high_contrast = false

# How much is seen of a faded piece in the story
const FADED = 0.35
# The high contrast view, and the outline of a piece there: thin in the other
# colour, and thick and strong when it lights up, of the colour of the token
# color.piece.highlight, dark enough to be seen on white, on black and on the
# board
const HIGH_CONTRAST_WHITE = Color(1, 1, 1)
const HIGH_CONTRAST_BLACK = Color(0.03, 0.03, 0.03)
const HIGH_CONTRAST_HIGHLIGHT = Color(0.784314, 0.294118, 0)
const OUTLINE_WIDTH = 3.5
const HIGHLIGHT_WIDTH = 10.0
const OUTLINE = preload("res://units/outline.tres")
# A faded piece in high contrast is not seen through: it gets the stripes of
# the schematic view, as in Penpot
const HATCH = preload("res://units/hatch.gdshader")
const SchematicView = preload("res://table/SchematicView.gd")
# The white pieces are of a pale wood, as birch, and the black ones of a cold
# dark one, as ebony: the textures are two browns, and under the candle the
# layers of a stack were hard to tell apart
const WHITE_WOOD = Color(1.12, 1.28, 1.42)
const BLACK_WOOD = Color(0.8, 0.82, 0.88)
# The candle and the fill lights leave some sides without any light, and the
# side of a white piece was as black as a black one. The wood gives back this
# part of the colour of its texture, so it is seen in the deepest shade; more
# than this and the pieces waiting in the dark of the trays seem to glow
const WHITE_IN_SHADE = 0.065
const BLACK_IN_SHADE = 0.06
# That light is warm, as what the walls of a tavern would give back
const SHADE_LIGHT = Color(1, 0.9, 0.74)
# A tampa turns around its middle, and is raised this much for its lower edge
# to rest where the flat cirya did, neither in the air nor in the wood
const STANDING_RISE = 0.854
# The grain is felt, not carved: the textures came with a relief three to six
# times as deep, and the wood looked painted
const GRAIN_DEPTH = 1.5
# No two pieces of wood are alike: every cirya shows another part of the
# grain, a little lighter or darker than the others
const SHADE = 0.05
# The pieces are carved, turned and polished: a smoother wood, which turns the
# light of the far side into small highlights on their edges. Its reflection is
# weak, as that of oiled wood: a stronger one, or a coat of varnish, makes the
# flat faces that catch the chandelier almost white, as if of metal
const POLISHED = 0.7
const REFLECTION = 0.2

func _ready():
    story_material = $Mesh.mesh.surface_get_material(0).duplicate()
    story_material.normal_scale = GRAIN_DEPTH
    var white = fleet and fleet.white
    var wood = WHITE_WOOD if white else BLACK_WOOD

    # The hallaciryar are carved figures, their texture is not a plain grain
    if type == "CIRYA":
        var hand = RandomNumberGenerator.new()
        hand.randomize()
        story_material.uv1_offset = Vector3(hand.randf(), hand.randf(), 0)
        var shade = 1.0 + hand.randf_range(-SHADE, SHADE)
        wood = Color(wood.r * shade, wood.g * shade, wood.b * shade)

    story_material.albedo_color = wood
    story_material.roughness = POLISHED
    story_material.metallic_specular = REFLECTION
    story_material.emission_enabled = true
    story_material.emission_operator = StandardMaterial3D.EMISSION_OP_MULTIPLY
    story_material.emission_texture = story_material.albedo_texture
    story_material.emission = SHADE_LIGHT
    story_material.emission_energy_multiplier = WHITE_IN_SHADE if white else BLACK_IN_SHADE
    $Mesh.set_surface_override_material(0, story_material)

    # A piece only ever falls straight down: everything else that moves it,
    # the hand, the way back to its fleet and the replays, puts it where it
    # goes. Free, the pieces that land on a stack push the ones below, which
    # slid off it or leaned over its edge after a big nossë broke up
    axis_lock_linear_x = true
    axis_lock_linear_z = true
    axis_lock_angular_x = true
    axis_lock_angular_y = true
    axis_lock_angular_z = true

    add_to_group("pieces")
    connect("mouse_entered", Callable(self, "_on_mouse_entered"))
    connect("mouse_exited", Callable(self, "_on_mouse_exited"))

func _on_mouse_entered():
    if !is_in_group("hand") and Match.can_take(get_instance_id()):
        _glow(true)

func _on_mouse_exited():
    if !is_in_group("hand"):
        _glow(false)

func show_selected():
    _glow(true)

func hide_selected():
    _glow(false)

func _glow(on):
    glowing = on
    _paint()

# A piece that cannot come into play yet is seen faded, over the glow
func fade(on):
    faded = on
    _paint()

# The high contrast view: pure white or pure black, outlined in the other colour,
# and a thick outline of a strong colour when it lights up
func set_high_contrast(on):
    if on != high_contrast:
        high_contrast = on
        _paint()

func _paint():
    $Mesh/Outline.visible = high_contrast

    if high_contrast:
        var face = HIGH_CONTRAST_WHITE if fleet.white else HIGH_CONTRAST_BLACK
        var material = StandardMaterial3D.new()
        material.albedo_color = face
        material.roughness = 0.9

        if faded:
            material = ShaderMaterial.new()
            material.shader = HATCH
            material.set_shader_parameter("face", face)
            material.set_shader_parameter("stripe", HIGH_CONTRAST_BLACK if fleet.white else HIGH_CONTRAST_WHITE)
            material.set_shader_parameter("period", SchematicView.HATCH_STEP * sqrt(0.5) / SchematicView.PENPOT_UNIT)
            material.set_shader_parameter("width", SchematicView.HIGH_CONTRAST_BORDER / SchematicView.PENPOT_UNIT)

        var outline = OUTLINE.duplicate()
        outline.set_shader_parameter("outline_color", HIGH_CONTRAST_HIGHLIGHT if glowing else (HIGH_CONTRAST_BLACK if fleet.white else HIGH_CONTRAST_WHITE))
        outline.set_shader_parameter("outline_width", HIGHLIGHT_WIDTH if glowing else OUTLINE_WIDTH)
        $Mesh.material_override = material
        $Mesh/Outline.material_override = outline
        return

    $Mesh.material_override = null
    var material = story_material

    if glowing or faded:
        material = story_material.duplicate()

    if glowing:
        material.emission_operator = StandardMaterial3D.EMISSION_OP_ADD
        material.emission_energy_multiplier = 0.2
        material.emission = Color(0.62, 0.27, 0.0) if fleet.white else Color(0.63, 0.34, 0.84)

    if faded:
        material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        material.albedo_color.a = FADED

    $Mesh.set_surface_override_material(0, material)

func toggle_block():
    if type != "CIRYA":
        return

    block = !block

    var transform = $Mesh.transform
    transform.basis = transform.basis.rotated(Vector3(1, 0, 0), PI / 2 if block else -PI / 2)
    transform.origin.y += STANDING_RISE if block else -STANDING_RISE
    $Mesh.transform = transform

func get_height():
    if type == "HALLACIRYA":
        return $CollisionShape3D.scale.y * 2

    # The cylinder of a cirya is flat by its scale, and its height is its own
    if !block:
        return $CollisionShape3D.shape.height * $CollisionShape3D.scale.y

    return $CollisionShape3D.scale.z * 2

# How far over its origin the lowest point of the body is (under it when it
# is negative): the hallacirya of each colour has its origin elsewhere
func get_bottom():
    var shape = $CollisionShape3D
    return (shape.transform * shape.shape.get_debug_mesh().get_aabb()).position.y

func get_notation_name():
    if type == "HALLACIRYA":
        return "H"
    elif block:
        return "T"

    return "C"
