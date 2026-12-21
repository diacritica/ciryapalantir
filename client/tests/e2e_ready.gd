extends SceneTree

# A player of a tournament gets ready for its first game, against a real
# server. With --host it is the organizer, in the background: it makes the
# tournament, under --name if given, writes its code in --code-file, and
# starts it once --players have come in, with an image that is not square.
# With --code it is the
# player: it enters, gets the image as the server keeps it, and when the round
# starts the screens of the tournament open, and the dialog to get ready over
# them, with its round and table, the two players and the minute running out.
# Escape does not take it away; once ready, with the bot of the server ready
# too, the game opens.
# There it resigns, and the end of a game of a tournament comes instead of
# the usual one; it reviews the game until the second round starts, when the
# dialog to get ready opens over the review and takes it to its new game.
# It resigns that one too and goes back to the tournament, which knows its
# two games without following it again.
# tests/e2e.sh starts the server, the two clients and the bots.

const TournamentGames = preload("res://core/TournamentGames.gd")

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
    menu.get_node("CreateTournament/Panel/Margin/Form/Columns/Left/NameSection/Input").text = _argument("--name=")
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
    # As the fourth player it may start at once, and the lobby goes before it
    # gets the image
    if is_instance_valid(lobby):
        yield(_until("with the image of the tournament", funcref(self, "_has_image")), "completed")
    else:
        print("the tournament started before the image came")
    if is_instance_valid(lobby) and lobby.image:
        check("square, as the server keeps it", lobby.image.get_size() == Vector2(512, 512))
        check("and shown", lobby.get_node("Panel/Margin/Form/Columns/Info/Header/Image/Picture").texture == lobby.image)

    yield(_until("the round starts and the dialog opens", funcref(self, "_dialog_open")), "completed")
    if !_dialog_open():
        return
    var screen = current_scene
    check("over the screens of the tournament, as a player", screen.live and screen.get_node("Player").visible)
    var dialog = screen.get_node("ReadyDialog")
    var game = TournamentGames.open_game(server.tournament)
    var seat = TournamentGames.seat_in(server.tournament, game)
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
    check("Escape does not take it away", is_instance_valid(dialog) and dialog.is_inside_tree() and current_scene == screen)

    button.emit_signal("pressed")
    yield(_until("ready, the game opens", funcref(self, "_in_game")), "completed")
    check("as this player", state.player == seat)
    yield(_end_and_review(game), "completed")
    yield(_next_game(game.room), "completed")

# It resigns at once, and the end of the tournament game comes. The second
# round may start as soon as it ends, and then there is no time to review
func _end_and_review(game):
    yield(_until("it can resign", funcref(self, "_can_resign")), "completed")
    state.resign()
    yield(_until("the game ends for the tournament", funcref(self, "_ended")), "completed")
    var ui = current_scene.get_node("UI")
    check("not the usual end", !ui.has_node("GameOver"))

    if !ui.has_node("TournamentOver"):
        check("or the next game already", ui.has_node("ReadyDialog"))
        print("e2e ready: the second round came before the end could be seen")
        return

    var dialog = ui.get_node("TournamentOver")
    check("with its round and table", dialog.get_node("Window/Box/Title/Label").text == "Ronda 1 · Mesa %d" % int(game.table))
    check("lost", dialog.get_node("Window/Box/Question").text == "Has perdido")
    check("given up, against whom", "se rinden" in dialog.get_node("Window/Box/Result").text and "contra " in dialog.get_node("Window/Box/Result").text)
    check("and what comes", "ronda 2" in dialog.get_node("Window/Box/Body").text)
    check("no rematch", !dialog.find_node("Rematch", true, false))

    dialog.get_node("Window/Box/Actions/Row/Review").emit_signal("pressed")
    yield(self, "idle_frame")

    if ui.has_node("ReadyDialog"):
        print("e2e ready: the second round came before the review")
        return

    print("e2e ready: the game is reviewed")
    check("the review starts from the end", current_scene.has_node("Replay") and current_scene.get_node("Replay").index == current_scene.get_node("Replay").playable())
    check("under the bar of the tournament", ui.has_node("TournamentReview") and "ronda 1" in ui.get_node("TournamentReview/Bar/Row/Text").text)
    check("the dialog is gone", !ui.has_node("TournamentOver"))

# The second round comes over the review, and takes it to the new game
func _next_game(first_room):
    yield(_until("the next game comes over the old one", funcref(self, "_ready_in_game")), "completed")

    if !_ready_in_game():
        return

    var ui = current_scene.get_node("UI")
    var dialog = ui.get_node("ReadyDialog")
    check("of the second round", dialog.get_node("Window/Box/Title/Label").text.begins_with("Ronda 2"))
    check("in its room", server.get_code() != first_room and state.player == dialog.seat)
    check("without the review", !current_scene.has_node("Replay") and !ui.has_node("TournamentReview"))
    yield(_until("the minute counts down", funcref(self, "_counting"), [dialog]), "completed")
    var old_scene = current_scene
    dialog.get_node("Window/Box/Actions/Ready").emit_signal("pressed")
    yield(_until("ready, the new game opens", funcref(self, "_in_new_game"), [old_scene]), "completed")
    check("in its room", server.get_code() != first_room)

    yield(_until("it can resign", funcref(self, "_can_resign")), "completed")
    state.resign()
    yield(_until("the game ends for the tournament", funcref(self, "_ended")), "completed")
    ui = current_scene.get_node("UI")
    check("the end of the second game", ui.has_node("TournamentOver"))

    if !ui.has_node("TournamentOver"):
        return

    check("the second round", ui.get_node("TournamentOver/Window/Box/Title/Label").text.begins_with("Ronda 2"))
    ui.get_node("TournamentOver/Window/Box/Actions/Row/Back").emit_signal("pressed")
    yield(_until("back in the tournament", funcref(self, "_in_tournament")), "completed")
    if _in_tournament():
        var screen = current_scene
        check("as its player", screen.live and screen.get_node("Player").visible and screen.tournament.me == "E2E")
        check("with its two games lost", screen.mine.get_node("Games").get_child_count() == 2 and screen.mine.get_node("Games").get_child(0).result == "Loss")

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

# In the lobby, or already in the tournament that started with it
func _is_player():
    if is_instance_valid(lobby):
        return lobby.is_player()
    return int(server.tournament.get("me", 0)) != 0

func _entrants_at_least(count):
    return lobby.entrants().size() >= count

# The lobby goes once the tournament starts
func _has_image():
    return !is_instance_valid(lobby) or lobby.image != null

func _started():
    return server.tournament.get("state", "") == "ROUNDS"

func _dialog_open():
    return _in_tournament() and current_scene.has_node("ReadyDialog")

func _in_tournament():
    return current_scene and current_scene.filename == "res://tournament/Tournament.tscn"

func _counting(dialog):
    var text = dialog.get_node("Window/Box/Countdown/Time").text
    return dialog.deadline >= 0 and text != "1:00" and text != "0:00"

func _in_game():
    return current_scene and current_scene.filename == "res://Game.tscn"

func _in_new_game(old_scene):
    return _in_game() and current_scene != old_scene and state.phase != state.Phase.WAITING

func _can_resign():
    return _in_game() and state.can_resign()

# The end of the tournament game, or the next game already there
func _ended():
    var ui = current_scene.get_node("UI") if _in_game() else null
    return ui and (ui.has_node("TournamentOver") or ui.has_node("ReadyDialog") or ui.has_node("GameOver"))

func _ready_in_game():
    return _in_game() and current_scene.get_node("UI").has_node("ReadyDialog")


func _argument(prefix):
    for argument in OS.get_cmdline_args():
        if argument.begins_with(prefix):
            return argument.trim_prefix(prefix)
    return ""
