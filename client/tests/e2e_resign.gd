extends SceneTree

# White gives up against a real server, through the real game scene: the
# button under the moves asks first, Escape goes on playing, and a move half
# made when white resigns does not stay on the board. tests/e2e.sh starts the
# server and the bot that plays black

const Status = preload("res://core/Status.gd")
const ResignButton = preload("res://ui/ResignButton.gd")

var server
var state
var game
var failures = 0

func _initialize():
    call_deferred("_play")

func check(label, condition):
    if !condition:
        failures += 1
        print("FAIL ", label)

func _play():
    server = get_root().get_node("Server")
    state = get_root().get_node("Match")

    if !server.logged_in():
        yield(server, "user_logged")

    server.join_room(_argument("--room="))
    yield(server, "connection_success")
    state.player = 1
    server.send_join_player(1, "white", "E2E")
    server.send_set_ready(true)

    while state.phase != state.Phase.MY_TURN:
        yield(self, "idle_frame")

    change_scene("res://Game.tscn")
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    game = current_scene
    var ui = game.get_node("UI")
    var button = ui.get_node("Resign")

    # The opening, and the turn of black
    for _turn in range(2):
        while state.phase != state.Phase.MY_TURN:
            yield(self, "idle_frame")

        _place_on_first_empty(true)

    while state.phase != state.Phase.MY_TURN:
        yield(self, "idle_frame")

    check("a player can resign", button.visible)
    check("it is grey", button.modulate == ResignButton.NORMAL)

    # It asks, and Escape is going on playing
    button.emit_signal("pressed")
    yield(self, "idle_frame")
    check("it asks first", ui.has_node("ResignDialog"))
    check("the button shows the dialog is its own", button.modulate == ResignButton.OPEN)
    check("it says who would win", "Bot" in ui.get_node("ResignDialog/Window/Box/Body").text)
    check("the table waits for the answer", ui.blocks_table())
    _press_escape()
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    check("Escape goes on playing", !ui.has_node("ResignDialog") and state.phase == state.Phase.MY_TURN)
    check("and the button is grey again", button.modulate == ResignButton.NORMAL)

    # A piece on the board, not sent, and then white gives up
    _place_on_first_empty(false)
    check("a move is half made", state.move_notation() != "")
    button.emit_signal("pressed")
    yield(self, "idle_frame")
    ui.get_node("ResignDialog/Window/Box/Actions/Row/Resign").emit_signal("pressed")

    var waited = 0

    while state.phase != state.Phase.FINISHED and waited < 300:
        yield(self, "idle_frame")
        waited += 1

    yield(create_timer(0.5), "timeout")
    check("the game is over", state.phase == state.Phase.FINISHED)
    check("black won by resignation", state.status.get("state") == "WIN_2")
    check("the button goes", !button.visible)
    check("the move half made is not on the board", Status.matches(state.status.board, state.board))
    var over = ui.get_node("GameOver")
    check("the result says who gave up: " + over.get_text(), over.get_node("Window/Box/Result").text == tr("Las blancas se rinden: ganan las negras"))
    check("and that white lost", over.get_node("Window/Box/Question").text == tr("Has perdido"))
    print("e2e resign: %d failures" % failures)
    quit(1 if failures else 0)

func _press_escape():
    var escape = InputEventAction.new()
    escape.action = "ui_cancel"
    escape.pressed = true
    Input.parse_input_event(escape)

# Like the bot: a flat cirya on the first empty square, from the fleet of the
# opponent in the opening; sent or only on the board
func _place_on_first_empty(send):
    var owner = 2 if state.opening() else 1

    for piece in game._pieces():
        if piece.player == owner and piece.get_notation_name() == "C" and state.board.square_of(piece.get_instance_id()) == null:
            game.take(piece)
            break

    for row in range(state.board.size()):
        for column in range(state.board.size()):
            if state.board.stack(Vector2(row, column)).empty():
                game.release(game.get_node("Board").tile(Vector2(row, column)))

                if send:
                    game._on_turn_confirmation(true)

                return

func _argument(prefix):
    for argument in OS.get_cmdline_args():
        if argument.begins_with(prefix):
            return argument.trim_prefix(prefix)

    return ""
