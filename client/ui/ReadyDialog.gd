extends Control

# Before each game of a tournament, its two players say they are ready, as
# in Penpot (Torneo — Listo para jugar): a veil that nothing behind it can be
# touched through, the round and the table, the two players as in the game,
# lit once ready, and the minute the server gives them. Whoever is not ready
# when it runs out loses the game, and both lose when neither is. It follows
# the room of the game, which Server is connected to: once both are ready
# the game starts and the menu opens it; when the minute runs out it says so
# and goes.

signal expired

const UI = preload("res://UI.gd")
const TournamentGames = preload("res://core/TournamentGames.gd")
const PLAYER_READY = preload("res://assets/interface/player_active.tres")
const PLAYER_WAITING = preload("res://assets/interface/player_waiting.tres")
const ICONS = {1: preload("res://assets/interface/white-icon.png"), 2: preload("res://assets/interface/black-icon.png")}
const SIDES = {1: "Ninquë", 2: "Morqua"}
# Milliseconds under which the countdown turns red, as the clock of the
# variant Short
const SHORT_TIME = 10000

@onready var Server = get_node("/root/Server")
@onready var Ready = $Window/Box/Actions/Ready

# The seat of the player who looks, the names by seat, and who is ready
var seat = 1
var names = {1: "", 2: ""}
var ready_seats = {1: false, 2: false}
# When the minute runs out, in the ticks of the engine, or -1 until the
# room says it
var deadline = -1

func _ready():
    $Window/Box/Body.text = tr("Si no estás listo cuando llegue a cero, pierdes la partida.") + "\n" + tr("Si no lo está ninguno de los dos, pierden los dos.")
    # A player can be called as any text of the game
    for panel in [$Window/Box/Players/Me, $Window/Box/Players/Rival]:
        panel.get_node("User").set_message_translation(false)
    Server.connect("notification_received", Callable(self, "_on_notification_received"))
    Ready.connect("pressed", Callable(self, "_on_ready_pressed"))
    Ready.grab_focus()
    _show()

func _exit_tree():
    Server.let_go(self)

# Calls this player to its game of the tournament: it takes its seat in the
# room, connects to it, and opens the dialog over that node, which it returns
static func call_to(parent, tournament, game):
    var server = parent.get_node("/root/Server")
    var match_state = parent.get_node("/root/Match")
    var seat = TournamentGames.seat_in(tournament, game)
    match_state.sandbox = false
    match_state.demo = false
    match_state.player = seat
    server.take_seat(game.room, seat)
    server.join_room(game.room)

    var dialog = load("res://ui/ReadyDialog.tscn").instantiate()
    dialog.name = "ReadyDialog"
    parent.add_child(dialog)
    dialog.open(int(game.round), int(game.table), seat, TournamentGames.name_of(tournament, game.white), TournamentGames.name_of(tournament, game.black))
    return dialog

# The game of round, or 0 for the final, and table, where this player has
# that seat against the other one
func open(round_number, table, player, white, black):
    seat = player
    names = {1: white, 2: black}
    $Window/Box/Title/Label.text = tr("Final") if round_number == 0 else tr("Ronda %d · Mesa %d") % [round_number, table]
    if is_inside_tree():
        _show()

func _on_notification_received(message):
    match message.type:
        "StatusResponse":
            var status = message.status
            if status.has("readyLeft"):
                deadline = Time.get_ticks_msec() + int(status.readyLeft)
            for player in status.get("players", {}):
                ready_seats[int(player)] = status.players[player].get("ready", false)
            _show()
        "ReadyChanged":
            ready_seats[int(message.params.player)] = message.params.ready
            _show()
        # The minute ran out: the game ends without being played
        "GameFinished":
            emit_signal("expired")
            queue_free()

func _on_ready_pressed():
    Ready.disabled = true
    Ready.release_focus()
    Server.send_set_ready(true)

func _process(_delta):
    _show_time()

func _show():
    _show_player($Window/Box/Players/Me, seat)
    _show_player($Window/Box/Players/Rival, 3 - seat)

    if ready_seats[seat]:
        Ready.disabled = true
        # The style of the focus would be drawn over the one of disabled
        Ready.release_focus()
        Ready.text = tr("Esperando a %s…") % names[3 - seat]
    else:
        Ready.text = tr("Estoy listo")

    _show_time()

func _show_player(panel, player):
    panel.get_node("Icon").texture = ICONS[player]
    panel.get_node("User").text = names[player]
    panel.get_node("Label").text = SIDES[player]
    panel.set("theme_override_styles/panel", PLAYER_READY if ready_seats[player] else PLAYER_WAITING)
    panel.get_node("CurrentTurn").visible = ready_seats[player]

func _show_time():
    var label = $Window/Box/Countdown/Time
    var left = max(deadline - Time.get_ticks_msec(), 0) if deadline >= 0 else 60000
    var seconds = int(ceil(left / 1000.0))
    label.text = "%d:%02d" % [seconds / 60, seconds % 60]
    label.set("theme_override_colors/font_color", UI.CLOCK_SHORT if left < SHORT_TIME else UI.CLOCK_RUNNING)
