extends Control

# The lobby of a tournament, Sala del torneo in Cirya DS: the tournament as it
# was created, its code to share, the format and the players who have come.
# Whoever organizes it does not play: they show under the name of the
# tournament, apart from the players.
# The organizer chooses the format here, because only here is it known how
# many will play: the pairings, the rounds and how many can come. Every
# format ends in a final of one game, the first with Ninquë against the
# second. The other players see the same without the controls, and wait,
# with their own row marked.
# The tournament is the server's: each control sends what it asks for, and
# the lobby shows what comes back. With the bot mode, bots of this client
# come in one after another, as people who got the code, each with a user of
# its own. Once the tournament starts the lobby only says so, and a player
# with a game is asked to get ready for it, see ReadyDialog: the rounds come
# later.

const EntrantRow = preload("res://tournament/EntrantRow.tscn")
const ReadyDialog = preload("res://ui/ReadyDialog.tscn")

# The systems of pairings as the server names them
const SWISS = "SWISS"
const LEAGUE = "LEAGUE"
const KNOCKOUT = "KNOCKOUT"
const PAIRINGS = [SWISS, LEAGUE, KNOCKOUT]
const MAX_PLAYERS = [4, 8, 16, 32, 64]
# Fewer than these are not a tournament
const MIN_PLAYERS = 4
# The names of the bots, in the order they come
const BOTS = [
    "faro", "bruma", "garza", "duna", "ventisca", "brisa", "cierzo", "rocío", "sauce", "marea", "coral", "ancla",
    "musgo", "lucero", "escarcha", "orilla", "penumbra", "astrolabio", "vela", "nácar", "tormenta", "polaris",
    "alcor", "rauda", "albor", "estela", "céfiro", "jade", "boreal", "ámbar", "sirga",
]
# The seconds between one bot and the next, more or less
const BOT_DELAY = 1.5
# A row that cannot change: color.text.accent and color.text.disabled in
# Cirya DS, as the Disabled variant of Stepper Row
const LABEL_COLOR = Color(1, 0.788235, 0.490196)
const LABEL_DISABLED = Color(0.478431, 0.352941, 0.196078)
# What a refused entry means for the one who wanted in
const REFUSED = {
    "TOURNAMENT_STARTED": "El torneo ya ha empezado: lo sigues sin jugar",
    "TOURNAMENT_FULL": "El torneo está lleno: lo sigues sin jugar",
}

onready var Server = get_node("/root/Server")
onready var Match = get_node("/root/Match")
onready var Info = $Panel/Margin/Form/Columns/Info
onready var Format = $Panel/Margin/Form/Columns/Info/FormatSection
onready var Players = $Panel/Margin/Form/Columns/Players
onready var Start = $Panel/Margin/Form/Start

# The tournament as the server sent it last, {} until it comes
var tournament = {}
var code = ""
# The image of the tournament: the one chosen when creating it, or the one
# the server has, asked again now and then while there is none
const IMAGE_ASKED_EVERY = 5000
var image = null
var image_asked = -IMAGE_ASKED_EVERY
# The name to join with, "" for whoever only looks or organizes
var join_name = ""
var refused = ""
# Whether bots come in, how many have been sent, and the names of those
# sent that have not come in yet
var bots = false
var bots_come = 0
var bots_on_the_way = []
var bot_delay = BOT_DELAY
# The room of the game this player was last asked to get ready for
var ready_room = ""

func _ready():
    $BotTimer.connect("timeout", self, "_bot_comes")
    Server.connect("tournament_message", self, "_on_tournament_message")
    for row in ["Pairing", "Rounds", "MaxPlayers"]:
        Format.get_node("Rows/%s/Less" % row).connect("pressed", self, "_step", [row, -1])
        Format.get_node("Rows/%s/More" % row).connect("pressed", self, "_step", [row, 1])
    Start.connect("pressed", self, "_on_start_pressed")

# The tournament just created by this user, with its image or null, and
# whether bots come in
func open_new(tournament_code, picture, with_bots):
    _open(tournament_code)
    image = picture
    bots = with_bots

# A tournament to play, entered with its code under that name
func join(tournament_code, name):
    _open(tournament_code)
    join_name = name

func _open(tournament_code):
    code = tournament_code
    tournament = {}
    image = null
    image_asked = -IMAGE_ASKED_EVERY
    join_name = ""
    refused = ""
    bots = false
    bots_come = 0
    bots_on_the_way = []
    $BotTimer.stop()
    Server.follow_tournament(code)

# Out of the lobby: a player waiting in it leaves it too, so that the place is
# free for someone else
func leave():
    $BotTimer.stop()

    if is_player() and tournament.get("state", "") == "LOBBY":
        Server.send_tournament("LeaveTournament")
        # The message goes out before the connection closes
        yield(get_tree().create_timer(0.2), "timeout")

    Server.leave_tournament()

func is_organizer():
    return tournament.get("organizer", false)

func is_player():
    return int(tournament.get("me", 0)) != 0

func entrants():
    return tournament.get("entrants", [])

func _on_tournament_message(message):
    if message.type == "Error":
        if REFUSED.has(message.params.get("code", "")):
            refused = REFUSED[message.params.code]
            join_name = ""
            _show()
        return

    var first = tournament.empty()
    tournament = message.tournament

    # Coming in: once, as a player, unless it is the organizer's or one is
    # already in it
    if first and join_name and !is_organizer() and !is_player():
        Server.send_tournament("JoinTournament", {"name": join_name})

    if message.type == "EntrantJoined":
        bots_on_the_way.erase(message.params.entrant.name)

    _wait_for_bot()
    _ask_for_image()
    _show()
    _get_ready()

    if message.type == "EntrantJoined" and !message.params.get("rejoined", false):
        _follow()

# ---- The format: what the organizer asks the server for

func _step(row, step):
    var format = tournament.format
    var change = {}

    match row:
        "Pairing":
            var system = PAIRINGS[wrapi(PAIRINGS.find(format.system) + step, 0, PAIRINGS.size())]
            change = {"system": system}
            # A Swiss tournament starts again from the rounds recommended
            if system == SWISS:
                change["rounds"] = 0
        "Rounds":
            change = {"rounds": int(clamp(int(format.rounds) + step, 1, _most_rounds()))}
        "MaxPlayers":
            var index = int(clamp(MAX_PLAYERS.find(int(format.maxPlayers)) + step, 0, MAX_PLAYERS.size() - 1))
            if MAX_PLAYERS[index] < entrants().size():
                return
            change = {"maxPlayers": MAX_PLAYERS[index]}

    Server.send_tournament("ChangeFormat", change)

# The rounds before the final. In a Swiss tournament about the logarithm of
# the players, so that one can be first alone; in a league one against each
# of the others, and one more to rest when they are odd; in a knockout the
# ones that halve the players until two are left. As the server has them
func recommended_rounds(count, system):
    match system:
        LEAGUE:
            return count if count % 2 else max(count - 1, 1)
        KNOCKOUT:
            return max(_halvings(count) - 1, 1)
    return max(_halvings(count), 1)

func _halvings(count):
    return int(ceil(log(max(count, 1)) / log(2)))

# The server counts a lobby with fewer than four as four
func _most_rounds():
    return max(max(entrants().size(), MIN_PLAYERS) - 1, 1)

func _hint():
    var count = entrants().size()
    match tournament.format.system:
        LEAGUE:
            if count % 2:
                return tr("Todos contra todos: con %d, cada uno descansa una ronda") % count
            return tr("Todos contra todos: %d rondas") % int(tournament.format.rounds)
        KNOCKOUT:
            return tr("Cada ronda deja fuera a la mitad, hasta la final")
    return tr("Para %d jugadores se recomiendan %d rondas") % [count, recommended_rounds(count, SWISS)]

# The organizer may give it an image after the others came in: they ask
# for it again with what happens in the tournament, now and then
func _ask_for_image():
    if image or OS.get_ticks_msec() - image_asked < IMAGE_ASKED_EVERY:
        return

    image_asked = OS.get_ticks_msec()
    Server.get_tournament_image(code, self, "_on_image")

func _on_image(response_code, bytes):
    var picture = Image.new()

    if response_code != 200 or picture.load_png_from_buffer(bytes) != OK:
        return

    image = ImageTexture.new()
    image.create_from_image(picture)
    _show()

# ---- The games

# The game of this player that is still to be played, with its room, or null
func my_game():
    var me = int(tournament.get("me", 0))
    var games = []
    for round_played in tournament.get("rounds", []):
        games += round_played.games
    if tournament.get("final"):
        games.append(tournament.final)

    for game in games:
        if me != 0 and me in [int(game.white), int(game.black)] and game.result == "" and game.get("room"):
            return game

    return null

# A new game for this player: it connects to its room, where its seat is,
# and says it is ready in the dialog, once for each game
func _get_ready():
    var game = my_game()

    if game == null or game.room == ready_room:
        return

    ready_room = game.room
    var seat = 1 if int(game.white) == int(tournament.me) else 2
    Match.sandbox = false
    Match.demo = false
    Match.player = seat
    Server.take_seat(game.room, seat)
    Server.join_room(game.room)

    var dialog = ReadyDialog.instance()
    dialog.name = "ReadyDialog"
    add_child(dialog)
    dialog.open(int(game.round), int(game.table), seat, _name_of(game.white), _name_of(game.black))
    dialog.connect("expired", self, "_on_ready_expired")

func _name_of(id):
    for entrant in entrants():
        if int(entrant.id) == int(id):
            return entrant.name
    return ""

# The minute ran out: the game is over, and so is its room
func _on_ready_expired():
    Server.leave_room()

func _on_start_pressed():
    Server.send_tournament("StartTournament")

# ---- The players

func _remove(id):
    Server.send_tournament("RemoveEntrant", {"id": id})

# The next bot is sent in a while, when there is room for it and the one
# before has come in
func _wait_for_bot():
    var room = tournament.get("state", "") == "LOBBY" and entrants().size() + bots_on_the_way.size() < int(tournament.format.maxPlayers)

    if bots and is_organizer() and room and bots_on_the_way.empty() and bots_come < BOTS.size():
        if $BotTimer.is_stopped():
            $BotTimer.start(bot_delay * rand_range(0.5, 1.5))
    else:
        $BotTimer.stop()

func _bot_comes():
    if !bots or bots_come >= BOTS.size():
        return
    bots_on_the_way.append(BOTS[bots_come])
    Server.start_tournament_bot(BOTS[bots_come])
    bots_come += 1

# Scrolls the list down to whoever has just come. The list knows its new
# height once its rows are sorted, a frame later.
func _follow():
    var scroll = Players.get_node("Scroll")
    yield(get_tree(), "idle_frame")
    scroll.scroll_vertical = int(scroll.get_v_scrollbar().max_value)

# ---- Showing it all

func _show():
    if tournament.empty():
        return

    var config = tournament.config
    var format = tournament.format
    var organizer = is_organizer()
    var lobby = tournament.state == "LOBBY"
    var count = entrants().size()
    var max_players = int(format.maxPlayers)
    var rounds = int(format.rounds)

    var header = Info.get_node("Header")
    header.get_node("Image/Picture").texture = image
    var titles = header.get_node("Titles")
    titles.get_node("Name").text = config.name if config.name else tr("Torneo sin nombre")
    titles.get_node("Organizer").text = tr("Organiza %s") % (config.organizer if config.organizer else tr("Organizador"))
    titles.get_node("Clocks").text = tr("Rondas de %d min · Final de %d min") % [int(config.clocks.rounds) / 60, int(config.clocks.final) / 60]
    titles.get_node("Rule").text = _rule()
    titles.get_node("Format").visible = !organizer or !lobby
    titles.get_node("Format").text = tr("%s · %d rondas · hasta %d jugadores") % [_pairing_name(), rounds, max_players]
    Info.get_node("Code/Value").text = code
    Info.get_node("Share/Value").text = "play.cirya.me/t/" + code

    Format.visible = organizer and lobby
    _show_row("Pairing", _pairing_name(), true, true)
    var fixed = format.system != SWISS
    _show_row("Rounds", str(rounds), !fixed and rounds > 1, !fixed and rounds < _most_rounds())
    var index = MAX_PLAYERS.find(max_players)
    _show_row("MaxPlayers", str(max_players), index > 0 and MAX_PLAYERS[index - 1] >= count, index < MAX_PLAYERS.size() - 1)
    Format.get_node("Rows/Rounds/Label").add_color_override("font_color", LABEL_DISABLED if fixed else LABEL_COLOR)
    Format.get_node("Hint").text = _hint()

    Players.get_node("Ribbon/Label").text = tr("Jugadores · %d / %d") % [count, max_players]
    var list = Players.get_node("Scroll/List")
    for row in list.get_children():
        list.remove_child(row)
        row.queue_free()
    for i in count:
        var entrant = entrants()[i]
        var row = EntrantRow.instance()
        list.add_child(row)
        row.show_player(i + 1, entrant.name)
        row.emphasis = "Mine" if int(entrant.id) == int(tournament.get("me", 0)) else "None"
        row.removable = organizer and lobby
        row.connect("removed", self, "_remove", [int(entrant.id)])

    Start.visible = organizer and lobby
    Start.disabled = count < MIN_PLAYERS
    var waiting = $Panel/Margin/Form/Waiting
    waiting.visible = !organizer or !lobby
    if refused:
        waiting.text = tr(refused)
    elif !lobby:
        waiting.text = tr("El torneo ha empezado")
    else:
        waiting.text = tr("Esperando a que empiece el torneo…")

func _show_row(row, value, less, more):
    var node = Format.get_node("Rows/" + row)
    node.get_node("Value").text = value
    node.get_node("Less").disabled = !less
    node.get_node("More").disabled = !more

func _rule():
    var rules = tournament.config.hennethAnnun
    if rules.rounds and rules.final:
        return tr("Henneth Annûn en todas las partidas")
    if rules.final:
        return tr("Henneth Annûn solo en la final")
    if rules.rounds:
        return tr("Henneth Annûn solo en las rondas")
    return tr("Sin Henneth Annûn")

# The name of a system of pairings as it is shown
func _pairing_name():
    match tournament.format.system:
        LEAGUE:
            return tr("Liga")
        KNOCKOUT:
            return tr("Eliminatoria")
    return tr("Suizo")
