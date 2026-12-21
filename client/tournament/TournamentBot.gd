extends Node

# A bot of the organizer's client that enters a tournament as one more
# player: it gets a user of its own from the server, which tells it apart
# from the organizer and from the other bots, connects to the tournament and
# joins it with its name. Each game of its own it plays with a BotPlayer, the
# bot of the rooms, which gets ready at once.

const BotPlayer = preload("res://BotPlayer.gd")
const Socket = preload("res://Socket.gd")
const RETRY_DELAY = 2
# The seconds it thinks before each turn, chosen for each game between these
const THINK_LEAST = 1.0
const THINK_MOST = 2.5

var tournament_url
# The websockets of the server, without a path, to make the url of a room
var sockets
# The rooms of the games it has played or plays
var rooms = []
var bot_name
var user = ""
var ws = null
var stopped = false
# The least and the most it thinks: the tests make it quicker
var think = Vector2(THINK_LEAST, THINK_MOST)

func start(users_url, server_sockets, code, name):
    sockets = server_sockets
    tournament_url = "%s/tournaments/%s" % [sockets, code]
    bot_name = name
    var request = HTTPRequest.new()
    add_child(request)
    request.request_completed.connect(_on_user.bind(request))
    # Without a cookie, the server makes a new user
    request.request(users_url, [], HTTPClient.METHOD_PUT)

func _on_user(_result, response_code, _headers, body, request):
    request.queue_free()

    if stopped:
        return

    if response_code != 200:
        push_error("the bot %s cannot log in: HTTP %d" % [bot_name, response_code])
        return

    user = JSON.parse_string(body.get_string_from_utf8())["id"]
    _connect()

func _connect():
    ws = Socket.new()
    ws.opened.connect(_on_open)
    ws.closed.connect(_on_closed)
    ws.message.connect(_on_data)

    if ws.open(tournament_url, ["Cookie: cirya-user=%s" % user]) != OK:
        _on_closed()

# Joining again only keeps the name, so it is safe after coming back
func _on_open():
    ws.send(Socket.encode({"type": "JoinTournament", "params": {"name": bot_name}}))

func _on_closed():
    if stopped:
        return

    # A timer of the bot goes with it, when it is stopped meanwhile
    var timer = Timer.new()
    timer.one_shot = true
    add_child(timer)
    timer.timeout.connect(_retry.bind(timer))
    timer.start(RETRY_DELAY)

func _retry(timer):
    timer.queue_free()

    if !stopped:
        _connect()

# A round has started, or it came back to one: the game of its own that is
# not over goes to a BotPlayer, once
func _on_data(text):
    var message = JSON.parse_string(text)

    if message.type == "Error" or !message.has("tournament"):
        return

    var tournament = message.tournament
    var me = int(tournament.get("me", 0))
    var games = []
    for round_played in tournament.get("rounds", []):
        games += round_played.games
    if tournament.get("final"):
        games.append(tournament.final)

    for game in games:
        var seat = 1 if int(game.white) == me else 2 if int(game.black) == me else 0
        if me == 0 or seat == 0 or game.result != "" or !game.get("room") or game.room in rooms:
            continue
        rooms.append(game.room)
        var player = BotPlayer.new()
        add_child(player)
        player.finished.connect(_on_game_finished.bind(player))
        # Slower than the bot of the rooms, so that its games can be watched
        player.delay = randf_range(think.x, think.y)
        # And it searches no longer than the most it thinks
        player.bot.time_limit = int(min(player.bot.time_limit, think.y * 1000))
        player.start("%s/rooms/%s" % [sockets, game.room], ["Cookie: cirya-user=%s" % user], seat, bot_name)

# Once the bot of the room has done with the end of its game
func _on_game_finished(_params, player):
    player.call_deferred("stop")

func _process(_delta):
    if ws:
        ws.poll()

func stop():
    stopped = true

    if ws:
        ws.close()

    queue_free()
