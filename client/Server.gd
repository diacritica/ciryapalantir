extends Node

# The connection with the server: the user, the rooms and the tournaments
# over HTTP, and the websockets of the room and of the tournament, which come
# back by themselves when they drop. A player of a tournament follows it while
# playing its games, so the two are apart.
#
# The server is, in this order: --server=host:port on the command line, the
# host of the page in a web build, the local server when running from the
# editor and play.cirya.me otherwise. The user is kept in user://, and
# --profile=name keeps another one, to run two clients on one computer:
#
#   godot --path client -- --server=127.0.0.1:3333 --profile=black

signal connection_error(error)
signal connection_success
signal connection_lost
signal notification_received(message)
signal room_created(id)
signal user_logged
signal tournament_created(code)
# The tournament could not be made, or followed: no tournament has that code,
# or the server did not answer
signal tournament_failed
signal tournament_message(message)

const Socket = preload("res://Socket.gd")

const PUBLIC_SERVER = "play.cirya.me:3333"
# The side of the image of a tournament, in pixels
const TOURNAMENT_IMAGE = 512
const LOCAL_SERVER = "127.0.0.1:3333"
# Seconds between attempts to reconnect, the last one repeated
const RETRY_DELAYS = [1, 2, 4, 8, 10]

var server = PUBLIC_SERVER
var secure = false
var profile = "default"
var config = ConfigFile.new()
var ws = null
var retries = 0
# The websocket of the tournament followed, and whether it ever opened: one
# that never did is a code that no tournament has
var tournament_ws = null
var tournament_retries = 0
var tournament_opened = false
# The tournament followed as the server sent it last, {} until it comes: the
# game of a tournament reads it, once the lobby that showed it is gone
var tournament = {}
# The least and the most the bots of a tournament think, in seconds, when the
# tests want them quicker; null for the usual
var tournament_bot_think = null
# What this client knows of the session: the user, the room, the seat taken
# and the names of the players by colour
var context = {}

func _ready():
    _read_command_line()
    config.load(_config_path())

    if config.has_section_key("user", "id"):
        context["user_id"] = config.get_value("user", "id")

    login_user()

func _read_command_line():
    if OS.has_feature("editor"):
        server = LOCAL_SERVER

    if OS.has_feature("web"):
        server = JavaScriptBridge.eval("location.host")
        secure = JavaScriptBridge.eval("location.protocol") == "https:"

    for argument in OS.get_cmdline_args() + OS.get_cmdline_user_args():
        if argument.begins_with("--server="):
            server = argument.trim_prefix("--server=")
        elif argument.begins_with("--profile="):
            profile = argument.trim_prefix("--profile=")

# Written down for the next time, with the user and the seats
func keep(section, key, value):
    config.set_value(section, key, value)
    config.save(_config_path())

# Godot 4 takes the old scene out of the tree as soon as the scene changes,
# and frees it later. A scene that listens to Server and Match lets them go
# when it leaves the tree, so that it hears nothing in between: a message of
# the server would reach a game that is no longer there
func let_go(node):
    for source in [self, get_node("/root/Match")]:
        for item in source.get_signal_list():
            for connection in source.get_signal_connection_list(item.name):
                if connection.callable.get_object() == node:
                    source.disconnect(item.name, connection.callable)

func _config_path():
    return "user://cirya-%s.cfg" % profile

func _url(path, websocket = false):
    var scheme = "ws" if websocket else "http"
    return "%s%s://%s%s" % [scheme, "s" if secure else "", server, path]

# The server keeps the user of the cookie, or gives a new one
func login_user():
    var headers = ["Cookie: cirya-user=%s" % context.user_id] if logged_in() else []
    $HttpClient.request_completed.connect(_on_user_request, CONNECT_ONE_SHOT)
    $HttpClient.request(_url("/users"), headers, HTTPClient.METHOD_PUT)

func _on_user_request(_result, response_code, _headers, body):
    if response_code != 200:
        # Tries again until the server answers
        push_error("cannot log in at %s: HTTP %d" % [server, response_code])
        get_tree().create_timer(RETRY_DELAYS[-1]).timeout.connect(login_user)
        return

    context["user_id"] = JSON.parse_string(body.get_string_from_utf8())["id"]
    config.set_value("user", "id", context.user_id)
    config.save(_config_path())
    emit_signal("user_logged")

func logged_in():
    return context.has("user_id")

func create_room():
    $HttpClient.request_completed.connect(_on_room_request, CONNECT_ONE_SHOT)
    $HttpClient.request(_url("/rooms"), [], HTTPClient.METHOD_PUT)

func _on_room_request(_result, response_code, _headers, body):
    if response_code != 200:
        push_error("cannot create a room: HTTP %d" % response_code)
        return

    emit_signal("room_created", JSON.parse_string(body.get_string_from_utf8())["id"])

func join_room(code):
    if context.has("room_id"):
        return

    context["room_id"] = code
    retries = 0
    _open_socket()

# Closes the connection to the room, to join another one later, and the one
# of the bot if there was one
func leave_room():
    stop_bot()

    for key in ["room_id", "player", "color", "white", "black"]:
        context.erase(key)

    if ws:
        ws.close()

    ws = null

# The seat of a game of a tournament, which is the player's from the start:
# it is not asked for, only kept. A room of an earlier game is left
func take_seat(code, player):
    if context.has("room_id") and context.room_id != code:
        leave_room()

    context["player"] = player
    context["color"] = "white" if player == 1 else "black"
    keep("seats", code, player)

# The seat this user took in a room, so it is taken again when coming back.
# 0 when it never sat there
func seat_in(code):
    return config.get_value("seats", code, 0)

func _open_socket():
    ws = Socket.new()
    ws.closed.connect(_on_socket_closed)
    ws.opened.connect(_on_socket_open)
    ws.message.connect(_on_data)

    var url = _url("/rooms/" + context.room_id, true)

    if ws.open(url, ["Cookie: cirya-user=%s" % context.user_id]) != OK:
        emit_signal("connection_error", "Cannot connect to %s" % url)

func _on_socket_open():
    retries = 0
    emit_signal("connection_success")

# The connection dropped: while the room is not left, it tries again. On
# connecting, the server sends the status of the room
func _on_socket_closed():
    if !context.has("room_id"):
        return

    emit_signal("connection_lost")
    var delay = RETRY_DELAYS[min(retries, RETRY_DELAYS.size() - 1)]
    retries += 1
    await get_tree().create_timer(delay).timeout

    if context.has("room_id"):
        _open_socket()

func _on_data(text):
    var message = JSON.parse_string(text)

    match message.type:
        "PlayerJoined":
            context[message.params.color] = message.params.name
        # A rematch starts with the players in each other's seats
        "StatusResponse", "StartGame":
            for seat in message.get("status", {}).get("players", {}).values():
                context[seat.color] = seat.name

    emit_signal("notification_received", message)

func _process(_delta):
    if ws:
        ws.poll()
    if tournament_ws:
        tournament_ws.poll()

func get_player_name(color):
    return context.get(color, "")

func get_code():
    return context.get("room_id", "")

# A bot of this client in the other seat of the room, see BotPlayer.gd
func start_bot(player, name):
    stop_bot()
    var bot = load("res://BotPlayer.gd").new()
    bot.name = "Bot"
    add_child(bot)
    bot.start(_url("/rooms/" + context.room_id, true), ["Cookie: cirya-user=%s" % context.user_id], player, name)
    return bot

func stop_bot():
    if has_node("Bot"):
        var bot = $Bot
        remove_child(bot)
        bot.stop()

func ws_send_message(data):
    ws.send(Socket.encode(data))

func send_join_player(player, color, name):
    context["player"] = player
    context["color"] = color
    config.set_value("seats", context.room_id, player)
    config.save(_config_path())
    ws_send_message({"type": "JoinGame", "params": {"player": player, "color": color, "name": name}})

# Leaves the seat before the game starts, so someone else can take it
func send_leave_game(player):
    config.set_value("seats", context.room_id, 0)
    config.save(_config_path())
    ws_send_message({"type": "LeaveGame", "params": {"player": player}})

# Only what changes: {"clock": seconds} or {"hennethAnnun": true}
func send_change_config(changes):
    ws_send_message({"type": "ChangeConfig", "params": changes})

# Each player takes the other seat after a rematch, and keeps it when it
# comes back to the room
func swap_seat():
    if !context.has("player"):
        return

    context["player"] = 3 - context.player
    context["color"] = "white" if context.player == 1 else "black"
    config.set_value("seats", context.room_id, context.player)
    config.save(_config_path())

# The player gives up the game, which the other one wins
func send_resign():
    ws_send_message({"type": "Resign", "params": {"player": context.player}})

# The answer to the offer of a rematch when a game ends
func send_rematch(accept):
    ws_send_message({"type": "Rematch", "params": {"player": context.player, "accept": accept}})

func send_set_ready(is_ready):
    ws_send_message({"type": "SetReady", "params": {"player": context.player, "ready": is_ready}})

# ---- Tournaments

# A request of its own, so that it never waits for another one, with a body
# in JSON. The callback gets the code of the answer and its body as text
func _request(path, method, body, target, callback):
    var bytes = Socket.encode(body).to_utf8_buffer() if body != null else PackedByteArray()
    _send_request(path, method, "application/json", bytes, target, callback, true)

# The same with the bytes of a file, whose answer is kept as bytes
func _request_bytes(path, method, type, bytes, target, callback):
    _send_request(path, method, type, bytes, target, callback, false)

func _send_request(path, method, type, bytes, target, callback, as_text):
    var request = HTTPRequest.new()
    add_child(request)
    request.request_completed.connect(_on_request.bind(request, target, callback, as_text))
    var headers = ["Content-Type: " + type]
    if logged_in():
        headers.append("Cookie: cirya-user=%s" % context.user_id)
    request.request_raw(_url(path), headers, method, bytes)

func _on_request(_result, response_code, _headers, body, request, target, callback, as_text):
    request.queue_free()
    if is_instance_valid(target):
        target.call(callback, response_code, body.get_string_from_utf8() if as_text else body)

# A new tournament, organized by this user: the body of PUT /tournaments in
# Protocol.md
func create_tournament(body):
    _request("/tournaments", HTTPClient.METHOD_PUT, body, self, "_on_tournament_request")

func _on_tournament_request(response_code, body):
    if response_code != 200:
        push_error("cannot create a tournament: HTTP %d" % response_code)
        emit_signal("tournament_failed")
        return

    emit_signal("tournament_created", JSON.parse_string(body)["id"])

# The image of a tournament this user organizes, as the frame of the picker
# shows it: the square in the middle, at 512 × 512 as the server expects
func set_tournament_image(code, texture):
    var picture = texture.get_image()
    var side = min(picture.get_width(), picture.get_height())
    var square = picture.get_region(Rect2i((picture.get_width() - side) / 2, (picture.get_height() - side) / 2, side, side))
    square.resize(TOURNAMENT_IMAGE, TOURNAMENT_IMAGE, Image.INTERPOLATE_CUBIC)
    _request_bytes("/tournaments/%s/image" % code, HTTPClient.METHOD_PUT, "image/png", square.save_png_to_buffer(), self, "_on_image_sent")

func _on_image_sent(response_code, _body):
    if response_code != 204:
        push_error("cannot keep the image of the tournament: HTTP %d" % response_code)

# The image of a tournament: the callback gets the code of the answer, 404
# while it has none, and the bytes of the PNG
func get_tournament_image(code, target, callback):
    _request_bytes("/tournaments/%s/image" % code, HTTPClient.METHOD_GET, "image/png", PackedByteArray(), target, callback)

# A game the server keeps, by the code of its room: the callback gets the code
# of the answer, 404 for one not kept, and its body, GameArchive in
# Protocol.md
func get_archived_game(code, target, callback):
    _request("/archive/games/%s" % code, HTTPClient.METHOD_GET, null, target, callback)

# Follows a tournament: the server sends it whole at once, and again with
# everything that happens to it
func follow_tournament(code):
    leave_tournament()
    context["tournament_id"] = code
    tournament_retries = 0
    tournament_opened = false
    _open_tournament_socket()

func leave_tournament():
    stop_tournament_bots()
    context.erase("tournament_id")
    tournament = {}

    # The old socket says nothing more, or its closing would count against
    # the next tournament followed
    if tournament_ws:
        for signal_name in ["closed", "opened", "message"]:
            for connection in tournament_ws.get_signal_connection_list(signal_name):
                tournament_ws.disconnect(signal_name, connection.callable)
        tournament_ws.close()

    tournament_ws = null

func get_tournament_code():
    return context.get("tournament_id", "")

func _open_tournament_socket():
    tournament_ws = Socket.new()
    tournament_ws.closed.connect(_on_tournament_closed)
    tournament_ws.opened.connect(_on_tournament_open)
    tournament_ws.message.connect(_on_tournament_data)
    var url = _url("/tournaments/" + context.tournament_id, true)

    if tournament_ws.open(url, ["Cookie: cirya-user=%s" % context.user_id]) != OK:
        _on_tournament_closed()

func _on_tournament_open():
    tournament_opened = true
    tournament_retries = 0

# A socket that opened once comes back; one that never did had a code that
# no tournament has, or no server behind
func _on_tournament_closed():
    if !context.has("tournament_id"):
        return

    # Once the socket is done with its signal, which it would be freed in
    if !tournament_opened:
        call_deferred("_fail_tournament")
        return

    var code = context.tournament_id
    var delay = RETRY_DELAYS[min(tournament_retries, RETRY_DELAYS.size() - 1)]
    tournament_retries += 1
    await get_tree().create_timer(delay).timeout

    if context.get("tournament_id", "") == code:
        _open_tournament_socket()

func _fail_tournament():
    if !context.has("tournament_id"):
        return

    leave_tournament()
    emit_signal("tournament_failed")

func _on_tournament_data(text):
    var message = JSON.parse_string(text)
    if message.has("tournament"):
        tournament = message.tournament
    emit_signal("tournament_message", message)

func send_tournament(type, params = {}):
    if tournament_ws and tournament_ws.is_open():
        tournament_ws.send(Socket.encode({"type": type, "params": params}))

# A bot of this client that enters the tournament as one more player, with a
# user of its own, see TournamentBot.gd
func start_tournament_bot(name):
    if !has_node("TournamentBots"):
        var bots = Node.new()
        bots.name = "TournamentBots"
        add_child(bots)

    var bot = load("res://tournament/TournamentBot.gd").new()
    if tournament_bot_think:
        bot.think = tournament_bot_think
    $TournamentBots.add_child(bot)
    bot.start(_url("/users"), _url("", true), context.tournament_id, name)
    return bot

func stop_tournament_bots():
    if has_node("TournamentBots"):
        var bots = $TournamentBots
        remove_child(bots)
        for bot in bots.get_children():
            bot.stop()
        bots.queue_free()
