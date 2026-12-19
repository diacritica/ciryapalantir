extends Node

# A bot of the organizer's client that enters a tournament as one more
# player: it gets a user of its own from the server, which tells it apart
# from the organizer and from the other bots, connects to the tournament and
# joins it with its name. It does not play its games yet.

const RETRY_DELAY = 2

var tournament_url
var bot_name
var user = ""
var ws = null
var stopped = false

func start(users_url, url, name):
    tournament_url = url
    bot_name = name
    var request = HTTPRequest.new()
    add_child(request)
    request.connect("request_completed", self, "_on_user", [request])
    # Without a cookie, the server makes a new user
    request.request(users_url, [], false, HTTPClient.METHOD_PUT)

func _on_user(_result, response_code, _headers, body, request):
    request.queue_free()

    if stopped:
        return

    if response_code != 200:
        push_error("the bot %s cannot log in: HTTP %d" % [bot_name, response_code])
        return

    user = JSON.parse(body.get_string_from_utf8()).result["id"]
    _connect()

func _connect():
    ws = WebSocketClient.new()
    ws.verify_ssl = false
    ws.connect("connection_established", self, "_on_open")
    ws.connect("connection_closed", self, "_on_closed")
    ws.connect("connection_error", self, "_on_closed")
    ws.connect("data_received", self, "_on_data")

    if ws.connect_to_url(tournament_url, [], false, ["Cookie: cirya-user=%s" % user]) != OK:
        _on_closed()

# Joining again only keeps the name, so it is safe after coming back
func _on_open(_protocol = ""):
    ws.get_peer(1).put_packet(JSON.print({"type": "JoinTournament", "params": {"name": bot_name}}).to_utf8())

func _on_closed(_clean = false):
    if stopped:
        return

    # A timer of the bot goes with it, when it is stopped meanwhile
    var timer = Timer.new()
    timer.one_shot = true
    add_child(timer)
    timer.connect("timeout", self, "_retry", [timer])
    timer.start(RETRY_DELAY)

func _retry(timer):
    timer.queue_free()

    if !stopped:
        _connect()

# Nothing to do with what happens yet: the games come later
func _on_data():
    ws.get_peer(1).get_packet()

func _process(_delta):
    if ws:
        ws.poll()

func stop():
    stopped = true

    if ws:
        ws.disconnect_from_host()

    queue_free()
