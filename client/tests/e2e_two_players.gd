extends SceneTree

# Two people in the same room, each with a client of its own, through the real
# menu and the real server. tests/e2e.sh runs it twice at once, with --seat=1
# and --seat=2 and a profile for each. Each one sits; Comenzar cannot be
# pressed until both have, and then only white presses it: black gets ready
# by itself, and the game starts for both

const Spanish = preload("res://tests/Spanish.gd")

var server
var state
var menu
var seat = 1
var failures = 0
var statuses = 0

func _initialize():
    await Spanish.choose(self)
    seat = int(_argument("--seat="))
    call_deferred("_play")

func check(label, condition):
    if !condition:
        failures += 1
        print("FAIL (seat %d) %s" % [seat, label])

func _play():
    server = get_root().get_node("Server")
    state = get_root().get_node("Match")

    if !server.logged_in():
        await server.user_logged

    server.connect("notification_received", Callable(self, "_on_notification"))
    change_scene_to_file("res://menus/MainMenu.tscn")
    await process_frame
    await process_frame
    menu = current_scene
    menu._enter_room(_argument("--room="))
    await _until("the status", "_has_status")

    var cards = menu.get_node("CreateGame/Panel/Margin/Form/Seats/Cards")
    var start = menu.get_node("CreateGame/Panel/Margin/Form/Start")
    var card = cards.get_node("WhiteButton" if seat == 1 else "BlackButton")
    check("Comenzar is there, but cannot be pressed", start.visible and start.disabled)

    card.emit_signal("pressed")
    card.get_node("Edit/InputName").text = "E2E %d" % seat
    card.get_node("Edit/PlayButton").emit_signal("pressed")
    await _until("the seat", "_seated", [seat])
    await _until("the other player", "_seated", [3 - seat], 20)
    check("with both seated it can be pressed", !start.disabled)
    check("and the game waits for it", current_scene == menu)

    if seat == 1:
        # Long enough for the other one to see that nothing starts by itself
        await create_timer(1.0).timeout
        start.emit_signal("pressed")

    await _until("the game", "_in_game", [], 20)
    check("its turn or the other one, from the first", state.turn == 1 and state.player == seat)
    check("white starts", state.current == 1)

    print("e2e two players (seat %d): %d failures" % [seat, failures])
    quit(1 if failures else 0)

func _on_notification(message):
    if message.type == "StatusResponse":
        statuses += 1

func _until(what, condition, arguments = [], seconds = 5):
    var waited = 0.0

    while !callv(condition, arguments) and waited < seconds:
        await create_timer(0.05).timeout
        waited += 0.05

    check("waiting for %s" % what, callv(condition, arguments))
    await process_frame

func _has_status():
    return statuses > 0

func _seated(player):
    return menu.seats.has(player)

func _in_game():
    return current_scene != null and current_scene.name == "Game" and state.status != null

func _argument(prefix):
    for argument in OS.get_cmdline_args() + OS.get_cmdline_user_args():
        if argument.begins_with(prefix):
            return argument.trim_prefix(prefix)

    return ""
