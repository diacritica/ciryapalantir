extends Node

# A game of a tournament, as in Penpot (the row of Torneo in Pantallas). UI
# adds it when the room is one of the tournament followed, for its players
# and for whoever watches it. When the game ends, TournamentOverDialog takes
# the place of the end of any other game, and nobody is sent away by itself:
# each one goes back to the tournament when it wants, or reviews the game
# meanwhile, with the arrows as in the demo and a bar on top that says how
# the round goes. A game over when it opens, as Repetir opens it, is reviewed
# from its start at once. A new round, the final and the end of the tournament
# are said as they come. Only when the next game of the player comes, the
# dialog to get ready opens over whatever there is, a few seconds after its
# game ended so that it sees how, and once both are ready the game opens
# there, without going through the tournament.

const BoardState = preload("res://core/BoardState.gd")
const DemoPanel = preload("res://ui/DemoPanel.gd")
const GameOverDialog = preload("res://ui/GameOverDialog.gd")
const TournamentGames = preload("res://core/TournamentGames.gd")
const TournamentOverDialog = preload("res://ui/TournamentOverDialog.tscn")
const TournamentReview = preload("res://ui/TournamentReview.tscn")

# Milliseconds the end of its game stays before the next game calls a player
const END_SHOWN = 5000

@onready var Server = get_node("/root/Server")
@onready var Match = get_node("/root/Match")
@onready var ui = get_parent()

# The room of this game, and how it ended, "" while it is played
var room = ""
var result = ""
var condition = ""
# When it ended, in the ticks of the engine
var ended_at = 0
# The room of the next game once it came, "" until then
var next_room = ""

func _ready():
    room = Server.get_code()
    Server.connect("tournament_message", Callable(self, "_on_tournament_message"))
    Server.connect("notification_received", Callable(self, "_on_notification"))

    if Match.phase == Match.Phase.FINISHED:
        call_deferred("review", false)
    else:
        call_deferred("_follow_on")

func _exit_tree():
    Server.let_go(self)

# Whoever does not play this game: the organizer, someone who follows the
# tournament, or a player who looks at another table
func watching():
    return Match.player == 0

# The game as the tournament has it, or null
func game():
    return TournamentGames.game_in(Server.tournament, room)

func game_over(game_result, game_condition):
    # The next game ended unplayed: the tournament says so
    if next_room:
        return

    result = game_result
    condition = game_condition
    ended_at = Time.get_ticks_msec()
    var dialog = TournamentOverDialog.instantiate()
    dialog.name = "TournamentOver"
    ui.add_child(dialog)
    dialog.connect("review_requested", Callable(self, "review"))
    dialog.connect("back_requested", Callable(ui, "_back_to_menu"))
    _show()
    _follow_on()

# The dialog makes way for the review, from the end of the game or from its
# start
func review(from_end = true):
    if ui.has_node("TournamentOver"):
        var dialog = ui.get_node("TournamentOver")
        ui.remove_child(dialog)
        dialog.queue_free()

    var bar = TournamentReview.instantiate()
    bar.name = "TournamentReview"
    ui.add_child(bar)
    bar.get_node("Bar/Row/Back").connect("pressed", Callable(ui, "_back_to_menu"))
    _show()

    # Given up before any turn, it has none, and the board stays empty
    var moves = Match.status.get("moves", []) if Match.status else []
    ui.get_parent().start_replay(moves, true, 1, self, from_end)

# The turn reviewed is chosen in the moves, and the help says where it is
func show_replay(index, replay):
    var text = ui.get_node("Moves/MovesText")
    text.deselect()

    if index > 0 and index - 1 < text.get_line_count():
        text.select(index - 1, 0, index - 1, text.get_line(index - 1).length())
        text.set_caret_line(index - 1)
        text.center_viewport_to_caret()

    var where = tr("Jugada %d de %d") % [index, replay.playable()] if index > 0 else tr("%d jugadas") % replay.playable()
    ui.help("%s · %s" % [where, tr(DemoPanel.REPLAY_KEYS)])

func _on_tournament_message(message):
    match message.type:
        "RoundStarted":
            var number = int(message.params.round)
            ui.say(tr("Empieza la final") if number == 0 else tr("Empieza la ronda %d") % number)
        "TournamentFinished":
            var champion = message.params.get("champion")
            ui.say(tr("El torneo ha terminado: gana %s.") % champion.name if champion else tr("El torneo ha terminado sin campeón."))

    if !message.has("tournament"):
        return

    _show()
    _follow_on()

# ---- What it says

func _show():
    var game = game()

    if game == null:
        return

    var round_number = int(game.round)

    if ui.has_node("TournamentOver") and result:
        var ribbon = tr("Final") if round_number == 0 else tr("Ronda %d · Mesa %d") % [round_number, int(game.table)]
        ui.get_node("TournamentOver").show_end(ribbon, _outcome(), _result(game), _coming(game))

    if ui.has_node("TournamentReview"):
        var text = ""
        if watching():
            text = tr("Repasas la final") if round_number == 0 else tr("Repasas la mesa %d de la ronda %d") % [int(game.table), round_number]
        else:
            text = tr("Repasas tu partida de la final") if round_number == 0 else tr("Repasas tu partida de la ronda %d") % round_number
        var left = _left(round_number)

        if left:
            text += " · " + left

        ui.get_node("TournamentReview/Bar/Row/Text").text = text

func _outcome():
    if watching():
        return GameOverDialog.result_line(result, condition)
    if result == "WIN_%d" % Match.player:
        return tr("¡Has ganado!")
    if result == "DRAW":
        return tr("Has empatado")
    return tr("Has perdido")

# Who won and how, the score and the other player; for whoever watches, the
# two players and the score
func _result(game):
    var white = TournamentGames.name_of(Server.tournament, game.white)
    var black = TournamentGames.name_of(Server.tournament, game.black)

    if watching():
        return "%s %s %s" % [white, TournamentGames.score(result), black]

    var rival = black if Match.player == 1 else white
    return "%s · %s %s" % [GameOverDialog.result_line(result, condition), TournamentGames.score(result), tr("contra %s") % rival]

# How the round goes and what comes for this player
func _coming(game):
    var round_number = int(game.round)

    if round_number == 0:
        return tr("Era la final: el torneo ha terminado.")

    if !watching() and TournamentGames.knocked_out(Server.tournament, result, Match.player):
        return tr("Quedas fuera del torneo: puedes seguirlo desde la sala.")

    var left = TournamentGames.left_in_round(Server.tournament, round_number, room)
    var now = tr("La ronda %d ha terminado.") % round_number

    if left == 1:
        now = tr("La ronda %d sigue: queda 1 partida por terminar.") % round_number
    elif left > 1:
        now = tr("La ronda %d sigue: quedan %d partidas por terminar.") % [round_number, left]

    if watching():
        return now

    if TournamentGames.round_follows(Server.tournament, round_number):
        return now + " " + tr("Cuando empiece la ronda %d, irás a tu nueva partida desde donde estés.") % (round_number + 1)

    return now + " " + tr("Si juegas la final, irás a ella desde donde estés.")

# The games of the round still to end, as the bar says it, or ""
func _left(round_number):
    var left = TournamentGames.left_in_round(Server.tournament, round_number, room)

    if left == 1:
        return tr("queda 1 partida por terminar")
    if left > 1:
        return tr("quedan %d partidas por terminar") % left
    return ""

# ---- The next game

# The next game of the player takes it there: at once from a game it
# watches, and from its own once over and seen
func _follow_on():
    if next_room or (!watching() and Match.phase != Match.Phase.FINISHED):
        return

    var next = TournamentGames.open_game(Server.tournament)

    if next == null or next.room == room:
        return

    var wait = END_SHOWN - (Time.get_ticks_msec() - ended_at) if ended_at else 0

    if wait > 0:
        get_tree().create_timer(wait / 1000.0).connect("timeout", Callable(self, "_follow_on"))
        return

    next_room = next.room
    ui.get_parent().stop_replay()

    for name in ["TournamentOver", "TournamentReview", "GameOver"]:
        if ui.has_node(name):
            var node = ui.get_node(name)
            ui.remove_child(node)
            node.queue_free()

    # The board of this game is left behind: the next one starts empty
    Match.leave()
    Match.set_board(BoardState.new(Match.board.size()))
    # Loaded here: ReadyDialog takes the colours of the clocks from UI
    var dialog = load("res://ui/ReadyDialog.gd").call_to(ui, Server.tournament, next)
    dialog.connect("expired", Callable(ui, "_back_to_menu"))

# Both ready: the next game opens, as it does from the tournament
func _on_notification(message):
    if !next_room:
        return

    if TournamentGames.opens(message):
        get_tree().change_scene_to_file("res://Game.tscn")
