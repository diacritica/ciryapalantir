extends SceneTree

# A player of a tournament loses its game in the middle and comes back with
# the code of the tournament, against a real server. With --part=first it
# enters the tournament with --code, gets ready for its first game, sees the
# name and the code of the tournament where the game shows its own, plays two
# turns and goes at once, as when the window closes, leaving the room of the
# game and the number of turns in --state-file. With --part=second, the same
# profile starts again from the menu: it enters the tournament with its code
# as anyone would, and without anything else it is back in the same game, in
# its seat, with the turns played, and it can go on. It resigns to end it.
# tests/e2e.sh starts the server, the organizer of tests/e2e_ready.gd and a
# bot of the server for the other seat.

const TournamentGames = preload("res://core/TournamentGames.gd")

# The seconds that anything has to come from the server
const PATIENCE = 30
# The turns this player plays before it goes
const TURNS = 2
# The name of the tournament, as tests/e2e.sh asks tests/e2e_ready.gd to make
# it: long enough to take two lines
const NAME = "Torneo de Invierno del Palantir"

var server
var state
var menu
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

    if !server.logged_in():
        yield(server, "user_logged")

    var first = _argument("--part=") == "first"

    if first:
        yield(_go_in_and_leave(), "completed")
    else:
        yield(_come_back(), "completed")

    print("e2e return (%s): %d failures" % ["first" if first else "second", failures])
    quit(1 if failures else 0)

func _go_in_and_leave():
    yield(_enter(), "completed")
    yield(_until("the round starts and the dialog opens", funcref(self, "_dialog_open")), "completed")
    if !_dialog_open():
        return
    var dialog = current_scene.get_node("ReadyDialog")
    yield(_until("the minute counts down", funcref(self, "_counting"), [dialog]), "completed")
    dialog.get_node("Window/Box/Actions/Ready").emit_signal("pressed")
    yield(_until("ready, the game opens", funcref(self, "_in_game")), "completed")
    if !_in_game():
        return
    _check_panel()

    var played = 0
    var waited = 0.0
    while played < TURNS and waited < PATIENCE:
        if state.phase == state.Phase.MY_TURN:
            _place_on_first_empty()
            played += 1
            # The turn goes before the next one is looked at
            while state.phase == state.Phase.MY_TURN and waited < PATIENCE:
                yield(create_timer(0.1), "timeout")
                waited += 0.1
        yield(create_timer(0.1), "timeout")
        waited += 0.1
    check("it plays its turns", played == TURNS)

    var file = File.new()
    file.open(_argument("--state-file="), File.WRITE)
    file.store_string(to_json({"room": server.get_code(), "seat": state.player, "turn": state.turn}))
    file.close()
    # As a window that closes: nobody says goodbye

func _come_back():
    var file = File.new()
    file.open(_argument("--state-file="), File.READ)
    var before = parse_json(file.get_as_text())
    file.close()

    yield(_enter(), "completed")
    yield(_until("back in its game, by itself", funcref(self, "_in_game")), "completed")
    if !_in_game():
        return
    check("the same game", server.get_code() == before.room)
    check("in its seat", state.player == int(before.seat))
    yield(_until("with the turns it played", funcref(self, "_at_turn"), [int(before.turn)]), "completed")
    check("the board of the server", state.status.get("board", {}).size() > 0)
    _check_panel()

    # It can go on: it plays one more turn when it comes, and resigns
    yield(_until("its turn comes", funcref(self, "_my_turn")), "completed")
    if _my_turn():
        var turn = state.turn
        _place_on_first_empty()
        yield(_until("the turn is played", funcref(self, "_at_turn"), [turn + 1]), "completed")
    yield(_until("it can resign", funcref(self, "_can_resign")), "completed")
    state.resign()
    yield(_until("the game ends for the tournament", funcref(self, "_ended")), "completed")

# Through the menu, with its code, as anyone would
func _enter():
    var join = "JoinTournament/Panel/Margin/Form/"
    var code = _argument("--code=")
    menu.get_node("Welcome/JoinTournamentButton").emit_signal("pressed")
    menu.get_node(join + "NameSection/InputName").text = "E2E"
    menu.get_node(join + "CodeSection/InputCode").text = code
    menu.get_node(join + "CodeSection/InputCode").emit_signal("text_changed", code)
    menu.get_node(join + "EnterButton").emit_signal("pressed")
    yield(_until("it is in the tournament", funcref(self, "_is_player")), "completed")

# The panel of the code names the tournament, and gives its code
func _check_panel():
    var panel = current_scene.get_node("UI/CodePanel")
    check("the panel names the tournament", panel.get_node("ShareText/Label").text == "Torneo" and panel.get_node("ShareText/Link").text == NAME)
    check("and gives its code", panel.get_node("CodeText/Label").text == "Código del torneo" and panel.get_node("CodeText/Code").text == _argument("--code="))
    check("the name takes two lines, and the code goes down", current_scene.get_node("UI").name_extra > 0 and panel.get_node("ShareText/Link").get_line_count() == 2)

# Like the bot: a flat cirya on the first empty square, from the fleet of the
# opponent in the opening
func _place_on_first_empty():
    var game = current_scene
    var owner = 3 - state.player if state.opening() else state.player

    for piece in game._pieces():
        if piece.player == owner and piece.get_notation_name() == "C" and state.board.square_of(piece.get_instance_id()) == null:
            game.take(piece)
            break

    for row in range(state.board.size()):
        for column in range(state.board.size()):
            if state.board.stack(Vector2(row, column)).empty():
                game.release(game.get_node("Board").tile(Vector2(row, column)))
                game._on_turn_confirmation(true)
                return

# It waits a frame at least, so that it can always be waited for
func _until(label, condition, arguments = []):
    yield(self, "idle_frame")
    var waited = 0.0
    while !condition.call_funcv(arguments) and waited < PATIENCE:
        yield(create_timer(0.1), "timeout")
        waited += 0.1
    check(label, condition.call_funcv(arguments))

func _is_player():
    return int(server.tournament.get("me", 0)) != 0

func _dialog_open():
    return current_scene and current_scene.filename == "res://tournament/Tournament.tscn" and current_scene.has_node("ReadyDialog")

func _counting(dialog):
    var text = dialog.get_node("Window/Box/Countdown/Time").text
    return dialog.deadline >= 0 and text != "1:00" and text != "0:00"

func _in_game():
    return current_scene and current_scene.filename == "res://Game.tscn" and state.phase != state.Phase.WAITING

func _at_turn(number):
    return state.turn >= number

func _my_turn():
    return _in_game() and state.phase == state.Phase.MY_TURN

func _can_resign():
    return _in_game() and state.can_resign()

func _ended():
    var ui = current_scene.get_node("UI") if _in_game() or current_scene.filename == "res://Game.tscn" else null
    return ui and (ui.has_node("TournamentOver") or ui.has_node("GameOver"))


func _argument(prefix):
    for argument in OS.get_cmdline_args():
        if argument.begins_with(prefix):
            return argument.trim_prefix(prefix)
    return ""
