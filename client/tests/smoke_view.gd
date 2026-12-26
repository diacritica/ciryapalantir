extends SceneTree

# Changes the view of a game in the sandbox with its buttons, from the story
# to the high contrast one and back, at once and without touching the board:
# the tavern goes and comes back, the board and the pieces turn plain and
# high contrast, and what is taken and where it can go light up strongly.
# Then its switch shows the board from above, with the pieces as tokens, and
# brings everything back as it was. Leaving the game goes back to the story
# seen from the side. From the client folder:
#
#   godot --headless --path . -s tests/smoke_view.gd

const Spanish = preload("res://tests/Spanish.gd")
const Notation = preload("res://core/Notation.gd")

var game
var ui
var state
var settings
var before
var failures = 0

func _initialize():
    await Spanish.choose(self)
    state = get_root().get_node("Match")
    settings = get_root().get_node("Settings")
    state.start_sandbox()
    before = settings.view
    settings.view = settings.STORY
    change_scene_to_file("res://Game.tscn")
    call_deferred("_play")

func check(label, condition):
    if !condition:
        failures += 1
        print("FAIL ", label)

func _play():
    await process_frame
    await process_frame
    game = current_scene
    ui = game.get_node("UI")

    # A placement on the board, to see that changing the view keeps it
    check("c3 written", game.play_written("c3") == "")
    var board = state.board.copy()
    var environment = game.get_node("WorldEnvironment").environment

    ui.get_node("View/HighContrast").emit_signal("pressed")
    _high_contrast(board)
    await _strong_lights()

    ui.get_node("View/Story").emit_signal("pressed")
    check("the story is chosen", settings.view == settings.STORY)
    check("the tavern comes back", game.get_node("table-tavern2").visible and game.get_node("Chandelier").visible)
    check("with its light", game.get_node("WorldEnvironment").environment == environment)
    check("and its depth of field", game.get_node("WorldEnvironment").camera_attributes is CameraAttributesPractical)
    check("the plain table goes", !game.has_node("HighContrastTable") and !game.has_node("HighContrastLight"))
    check("the wooden board comes back", !game.get_node("Board").has_node("HighContrast") and game.get_node("Board/tabletop-5x5-wood/5x5-wood").visible)
    check("and the wooden pieces", game.get_node("Pieces").get_child(0).get_node("Mesh").material_override == null)
    check("the story button shows chosen", ui.get_node("View/Story").modulate == ui.VIEW_CHOSEN)
    check("the help of the tavern comes back", ui.get_node("HelpPanel/AdviceLavel").get_theme_constant("outline_size") > 0)
    check("the board is still the same", state.board.equals(board) and state.move_notation() == "c3")

    await _schematic(board)

    # The high contrast view and the schematic one last while in the game
    ui.get_node("View/HighContrast").emit_signal("pressed")
    ui.get_node("View/Schematic").button_pressed = true
    ui._back_to_menu()
    check("leaving the game goes back to the story", settings.view == settings.STORY)
    check("and to the side", !settings.schematic)
    await process_frame
    await process_frame

    settings.view = before
    print("smoke view: %d failures" % failures)
    quit(1 if failures else 0)

func _high_contrast(board):
    check("the high contrast view is chosen", settings.view == settings.HIGH_CONTRAST)
    check("the high contrast button shows chosen", ui.get_node("View/HighContrast").modulate == ui.VIEW_CHOSEN and ui.get_node("View/Story").modulate == ui.VIEW_OTHER)
    var help = ui.get_node("HelpPanel/AdviceLavel")
    check("the help is white on black", help.get("theme_override_colors/font_color") == ui.HIGH_CONTRAST_HELP_TEXT and ui.get_node("HelpPanel").get("theme_override_styles/panel").bg_color == ui.HIGH_CONTRAST_HELP_BACKGROUND)
    check("without the dark outline", help.get_theme_constant("outline_size") == 0)

    for name in ["table-tavern2", "candle-tavern3", "wood-mug3", "Particles", "Chandelier", "LanternWhite", "Overhead", "TrayGlint1", "PieceSheen1"]:
        check("no %s" % name, !game.get_node(name).visible)

    var environment = game.get_node("WorldEnvironment").environment
    check("no effects", !environment.glow_enabled and !environment.ssao_enabled and !environment.fog_enabled)
    check("and everything sharp", game.get_node("WorldEnvironment").camera_attributes == null)
    check("a plain table and an even light", game.has_node("HighContrastTable") and game.has_node("HighContrastLight"))
    check("the plain board instead of the wooden one", game.get_node("Board").has_node("HighContrast") and !game.get_node("Board/tabletop-5x5-wood/5x5-wood").visible)

    var white = true
    var black = true

    for piece in game._pieces():
        var color = piece.get_node("Mesh").material_override.albedo_color
        var outline = piece.get_node("Mesh/Outline").material_override.get_shader_parameter("outline_color")

        if piece.fleet.white:
            white = white and color == piece.HIGH_CONTRAST_WHITE and outline == piece.HIGH_CONTRAST_BLACK
        else:
            black = black and color == piece.HIGH_CONTRAST_BLACK and outline == piece.HIGH_CONTRAST_WHITE

    check("white pieces pure white outlined in black", white)
    check("black pieces pure black outlined in white", black)
    check("the board is the same", state.board.equals(board) and state.move_notation() == "c3")

    # The coordinates are printed: the ones over the board are not needed
    ui.get_node("MoveEntry/Handle").emit_signal("pressed")
    check("no coordinates over the high contrast board", !game.get_node("Board").has_node("Coordinates") or !game.get_node("Board/Coordinates").visible)
    ui.get_node("MoveEntry/Handle").emit_signal("pressed")

# The switch raises the camera over the board: the pieces become tokens in
# their fans and the trays go to the side. Switched off, everything is back
func _schematic(board):
    var camera = game.get_viewport().get_camera_3d()
    var side = camera.global_transform
    var fleet = game.get_node("Fleet").global_transform
    var c3 = instance_from_id(state.board.stack(Notation.parse_square("c3"))[0])
    var tile = game.get_node("Board").tile(Notation.parse_square("c3")).global_position

    ui.get_node("View/Schematic").button_pressed = true
    check("the schematic view is chosen", settings.schematic and game.schematic.active())
    await create_timer(game.schematic.DURATION + 0.3).timeout
    check("the camera is up", game.schematic.up())
    check("looking straight down, without perspective", camera.projection == Camera3D.PROJECTION_ORTHOGONAL and camera.global_transform.basis.z.is_equal_approx(Vector3.UP))
    check("as the picture of the scene", game.get_node("View3D").get_child(0).global_transform.is_equal_approx(camera.global_transform))
    check("the tokens are drawn over it", game.has_node("SchematicTokens") and game.get_node("SchematicTokens").get_index() == game.get_node("Picture3D").get_index() + 1)
    check("instead of the pieces", !c3.get_node("Mesh").visible and c3.freeze)
    check("the cirya alone in the middle of c3", is_equal_approx(c3.global_position.x, tile.x) and is_equal_approx(c3.global_position.z, tile.z))
    check("and the mouse finds it by its token", game.schematic.piece_at(camera.unproject_position(c3.global_position)) == c3)
    check("the trays go to the side", !game.get_node("Fleet").global_transform.is_equal_approx(fleet))

    ui.get_node("View/Schematic").button_pressed = false
    check("off again", !settings.schematic)
    await create_timer(game.schematic.DURATION + 0.3).timeout
    check("the camera is back", !game.schematic.active() and camera.projection == Camera3D.PROJECTION_PERSPECTIVE and camera.global_transform.is_equal_approx(side))
    check("no tokens", !game.has_node("SchematicTokens"))
    check("the pieces again", c3.get_node("Mesh").visible and !c3.freeze)
    check("the trays back", game.get_node("Fleet").global_transform.is_equal_approx(fleet))
    check("and the board the same", state.board.equals(board) and state.move_notation() == "c3")

# What is taken has a thick outline of a strong colour, and the squares it
# can go to get a frame of it, with the board seen inside
func _strong_lights():
    var piece = instance_from_id(state.board.stack(Notation.parse_square("c3"))[0])
    game.take(piece)
    var outline = piece.get_node("Mesh/Outline").material_override
    check("the piece taken has the strong outline", outline.get_shader_parameter("outline_color") == piece.HIGH_CONTRAST_HIGHLIGHT and outline.get_shader_parameter("outline_width") == piece.HIGHLIGHT_WIDTH)

    var tile = game.get_node("Board").tile(Notation.parse_square("c3"))
    check("its square lights up", tile.visible)
    var light = tile.get_node("MeshInstance3D").material_override
    check("a frame of the strong colour", light is ShaderMaterial and light.get_shader_parameter("color") == tile.HIGH_CONTRAST_TARGET)
    var outer = light.get_shader_parameter("outer")
    var inner = light.get_shader_parameter("inner")
    check("inside the lines, with the board in the middle", outer < game.get_node("Board").TILE_STEP / 2 and inner > 0.5 and inner < outer)

    # A piece that cannot come into play is striped, not seen through
    var waiting = game._pieces().filter(func(each): return each.get_notation_name() == "H")[0]
    waiting.fade(true)
    var striped = waiting.get_node("Mesh").material_override
    check("a faded piece is striped", striped is ShaderMaterial and striped.shader == waiting.HATCH and striped.get_shader_parameter("face").a == 1.0)
    waiting.fade(false)
    check("and plain again", waiting.get_node("Mesh").material_override is StandardMaterial3D)

    game.release(tile)
    await process_frame
    check("dropped, it is outlined as before", piece.get_node("Mesh/Outline").material_override.get_shader_parameter("outline_color") == piece.HIGH_CONTRAST_BLACK or piece.get_node("Mesh/Outline").material_override.get_shader_parameter("outline_color") == piece.HIGH_CONTRAST_WHITE)
