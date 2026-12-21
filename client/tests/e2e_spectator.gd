extends SceneTree

# Comes to watch a game already started or finished through the real menu,
# which has to open the game scene with the board of the server

const Status = preload("res://core/Status.gd")

var failures = 0

func _initialize():
    call_deferred("_watch")

func check(label, condition):
    if !condition:
        failures += 1
        print("FAIL ", label)

func _watch():
    var server = get_root().get_node("Server")
    var state = get_root().get_node("Match")

    if !server.logged_in():
        await server.user_logged

    change_scene_to_file("res://menus/MainMenu.tscn")
    await process_frame
    await process_frame
    current_scene._enter_room(_argument("--room="))

    var waited = 0.0
    while current_scene.name != "Game" and waited < 5:
        await create_timer(0.1).timeout
        waited += 0.1

    await process_frame
    await process_frame
    check("the menu opens the game", current_scene.name == "Game")
    check("as a spectator", state.player == 0)
    check("with the board of the server", state.status != null and Status.matches(state.status.board, state.board))
    check("and the moves", current_scene.get_node("UI/Moves/MovesText").get_line_count() == state.status.moves.size())
    check("a spectator cannot resign", !current_scene.get_node("UI/Resign").visible)

    # A spectator moves the head around the board like a player
    var camera = current_scene.get_viewport().get_camera_3d()
    var start = camera.global_transform
    current_scene.sway.update(10.0, Vector2(1, 1))
    check("and can look from another place", camera.global_transform.origin.y > start.origin.y + 1)
    current_scene.sway.update(10.0, Vector2.ZERO)
    check("and back", camera.global_transform.is_equal_approx(start))
    print("e2e spectator: %d failures" % failures)
    quit(1 if failures else 0)

func _argument(prefix):
    for argument in OS.get_cmdline_args() + OS.get_cmdline_user_args():
        if argument.begins_with(prefix):
            return argument.trim_prefix(prefix)

    return ""
