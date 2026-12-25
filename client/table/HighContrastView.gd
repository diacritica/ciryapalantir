extends RefCounted

# The look of the table of Game, story or high contrast, changed at once without
# loading the scene again. The high contrast view hides the tavern: its table and
# what is on it, the dust in the air and its lights, and lights all evenly
# from above over a plain grey table, with plain trays. The pieces and the
# board change their own looks

const TAVERN = ["table-tavern2", "candle-tavern3", "candle-tavern4", "wood-mug3", "wood-mug4", "Particles", "Particles2", "Chandelier", "LanternWhite", "LanternBlack", "Overhead", "TrayGlint1", "TrayGlint2", "PieceSheen1", "PieceSheen2"]
const HIGH_CONTRAST_BACKGROUND = Color(0.16, 0.16, 0.17)
const HIGH_CONTRAST_TABLE = Color(0.24, 0.24, 0.25)
const HIGH_CONTRAST_TRAY = Color(0.46, 0.46, 0.48)
const HIGH_CONTRAST_TABLE_HEIGHT = -0.42

var game = null
# What the story view shows, to come back to it: the environment of the
# tavern, its depth of field and which of its nodes were visible
var story_environment = null
var story_attributes = null
var tavern_shown = {}

func _init(table):
    game = table
    story_environment = game.get_node("WorldEnvironment").environment
    story_attributes = game.get_node("WorldEnvironment").camera_attributes

    for name in TAVERN:
        if game.has_node(name):
            tavern_shown[name] = game.get_node(name).visible

func show(high_contrast):
    for name in tavern_shown:
        game.get_node(name).visible = tavern_shown[name] and !high_contrast

    game.get_node("WorldEnvironment").environment = _high_contrast_environment() if high_contrast else story_environment
    # Everything sharp in the high contrast view
    game.get_node("WorldEnvironment").camera_attributes = null if high_contrast else story_attributes

    if high_contrast and !game.has_node("HighContrastTable"):
        _set_the_high_contrast_table()
    elif !high_contrast and game.has_node("HighContrastTable"):
        for name in ["HighContrastTable", "HighContrastLight"]:
            var node = game.get_node(name)
            game.remove_child(node)
            node.queue_free()

    var tray = null

    if high_contrast:
        tray = StandardMaterial3D.new()
        tray.albedo_color = HIGH_CONTRAST_TRAY
        tray.roughness = 1.0

    for fleet in [game.get_node("Fleet"), game.get_node("Fleet2")]:
        _paint_meshes(fleet, tray)

# Even light and no effects: no glow, depth of field, ambient occlusion or fog
func _high_contrast_environment():
    var environment = Environment.new()
    environment.background_mode = Environment.BG_COLOR
    environment.background_color = HIGH_CONTRAST_BACKGROUND
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    environment.ambient_light_color = Color(1, 1, 1)
    environment.ambient_light_energy = 0.6
    environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
    return environment

func _set_the_high_contrast_table():
    var plain = StandardMaterial3D.new()
    plain.albedo_color = HIGH_CONTRAST_TABLE
    plain.roughness = 1.0

    var plane = PlaneMesh.new()
    plane.size = Vector2(400, 400)
    var table = MeshInstance3D.new()
    table.name = "HighContrastTable"
    table.mesh = plane
    table.material_override = plain
    table.position.y = HIGH_CONTRAST_TABLE_HEIGHT
    game.add_child(table)

    # From above and a little from the side of player 1, with soft shadows
    var light = DirectionalLight3D.new()
    light.name = "HighContrastLight"
    light.light_energy = 0.7
    light.shadow_enabled = true
    # Shadows that darken to 45%, as their grey colour did in Godot 3
    light.shadow_opacity = 0.55
    light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    light.rotation_degrees = Vector3(-70, 30, 0)
    game.add_child(light)

func _paint_meshes(node, material):
    for child in node.get_children():
        if child is MeshInstance3D:
            child.material_override = material

        if !child.is_in_group("pieces"):
            _paint_meshes(child, material)
