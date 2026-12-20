extends SceneTree

# A player of a tournament gets ready for its first game, against a real
# server. With --host it is the organizer, in the background: it makes the
# tournament, writes its code in --code-file, and starts it once --players
# have come in, with an image that is not square. With --code it is the
# player: it enters, gets the image as the server keeps it, and when the round
# starts the dialog to get ready opens over the lobby, with its round and
# table, the two players and the minute running out. Escape does not take it
# away; once ready, with the bot of the server ready too, the game opens.
# tests/e2e.sh starts the server, the two clients and the bots.

# The seconds that anything has to come from the server
const PATIENCE = 30

var server
var state
var menu
var lobby
var failures = 0

func _initialize():
    TranslationServer.set_locale("es")
    change_scene("res://menus/MainMenu.tscn")
    call_deferred("_play")

func check(label, condition):
    if !condition:
        failures += 1
        print("FAIL ", label)

func _play():
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    server = get_root().get_node("Server")
    state = get_root().get_node("Match")
    menu = current_scene
    lobby = menu.get_node("TournamentRoom")

    if !server.logged_in():
        yield(server, "user_logged")

    var code = _argument("--code=")

    if code:
        yield(_get_ready(code), "completed")
    else:
        yield(_host(), "completed")

    print("e2e ready (%s): %d failures" % ["player" if code else "host", failures])
    quit(1 if failures else 0)

func _host():
    menu.get_node("Welcome/TournamentButton").emit_signal("pressed")
    menu.get_node("CreateTournament/Panel/Margin/Form/Columns/Left/OrganizerSection/Input").text = "e2e"
    var picture = Image.new()
    picture.create(96, 48, false, Image.FORMAT_RGB8)
    picture.fill(Color(0.8, 0.2, 0.1))
    var texture = ImageTexture.new()
    texture.create_from_image(picture)
    menu.get_node("CreateTournament/Panel/Margin/Form/Columns/Left/ImageSection/ImagePicker").image = texture
    menu.get_node("CreateTournament/Panel/Margin/Form/CreateMargin/Create").emit_signal("pressed")
    yield(_until("the tournament is made", funcref(self, "_lobby_open")), "completed")

    var file = File.new()
    file.open(_argument("--code-file="), File.WRITE)
    file.store_string(lobby.code)
    file.close()

    yield(_until("the players come in", funcref(self, "_entrants_at_least"), [int(_argument("--players="))]), "completed")
    lobby.get_node("Panel/Margin/Form/Start").emit_signal("pressed")
    yield(_until("it starts", funcref(self, "_started")), "completed")

func _get_ready(code):
    var join = "JoinTournament/Panel/Margin/Form/"
    menu.get_node("Welcome/JoinTournamentButton").emit_signal("pressed")
    menu.get_node(join + "NameSection/InputName").text = "E2E"
    menu.get_node(join + "CodeSection/InputCode").text = code
    menu.get_node(join + "CodeSection/InputCode").emit_signal("text_changed", code)
    menu.get_node(join + "EnterButton").emit_signal("pressed")
    yield(_until("it enters the tournament", funcref(self, "_is_player")), "completed")
    yield(_until("with the image of the tournament", funcref(self, "_has_image")), "completed")
    if lobby.image:
        check("square, as the server keeps it", lobby.image.get_size() == Vector2(512, 512))
        check("and shown", lobby.get_node("Panel/Margin/Form/Columns/Info/Header/Image/Picture").texture == lobby.image)

    yield(_until("the round starts and the dialog opens", funcref(self, "_dialog_open")), "completed")
    if !lobby.has_node("ReadyDialog"):
        return
    var dialog = lobby.get_node("ReadyDialog")
    var game = lobby.my_game()
    var seat = 1 if int(game.white) == int(lobby.tournament.me) else 2
    check("with its round and table", dialog.get_node("Window/Box/Title/Label").text == "Ronda 1 · Mesa %d" % int(game.table))
    check("this player first, on its side", dialog.get_node("Window/Box/Players/Me/User").text == "E2E" and dialog.seat == seat)
    check("its seat is taken in the room", state.player == seat and server.get_code() == game.room)
    yield(_until("the minute counts down", funcref(self, "_counting"), [dialog]), "completed")
    var button = dialog.get_node("Window/Box/Actions/Ready")
    check("it can get ready", !button.disabled and button.text == "Estoy listo")

    var escape = InputEventAction.new()
    escape.action = "ui_cancel"
    escape.pressed = true
    Input.parse_input_event(escape)
    Input.flush_buffered_events()
    for i in 10:
        yield(self, "idle_frame")
    check("Escape does not take it away", is_instance_valid(dialog) and dialog.is_inside_tree() and menu.get_node("TournamentRoom").visible)

    button.emit_signal("pressed")
    yield(_until("ready, the game opens", funcref(self, "_in_game")), "completed")
    check("as this player", state.player == seat)

# It waits a frame at least, so that it can always be waited for
func _until(label, condition, arguments = []):
    yield(self, "idle_frame")
    var waited = 0.0
    while !condition.call_funcv(arguments) and waited < PATIENCE:
        yield(create_timer(0.1), "timeout")
        waited += 0.1
    check(label, condition.call_funcv(arguments))

func _lobby_open():
    return lobby.visible and !lobby.tournament.empty()

func _is_player():
    return lobby.is_player()

func _entrants_at_least(count):
    return lobby.entrants().size() >= count

func _has_image():
    return lobby.image != null

func _started():
    return lobby.tournament.get("state", "") == "ROUNDS"

func _dialog_open():
    return is_instance_valid(lobby) and lobby.has_node("ReadyDialog")

func _counting(dialog):
    var text = dialog.get_node("Window/Box/Countdown/Time").text
    return dialog.deadline >= 0 and text != "1:00" and text != "0:00"

func _in_game():
    return current_scene and current_scene.filename == "res://Game.tscn"

func _argument(prefix):
    for argument in OS.get_cmdline_args():
        if argument.begins_with(prefix):
            return argument.trim_prefix(prefix)
    return ""
