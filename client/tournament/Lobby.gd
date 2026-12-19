extends Control

# The lobby of a tournament, Sala del torneo in Cirya DS: the tournament as it
# was created, its code to share, the format and the players who have come.
# Whoever organizes it does not play: they show under the name of the
# tournament, apart from the players.
# The organizer chooses the format here, because only here is it known how
# many will play: the pairings, the rounds and how many can come. Every
# format ends in a final of one game, the first with Ninquë against the
# second. The other players see the same without the controls, and wait.
# There are no tournaments on the server yet: the code is made here. With the
# bot mode, bots come in one after another, as people who got the code.

const EntrantRow = preload("res://tournament/EntrantRow.tscn")

# The letters of a code, without the ones that look like others (0 and O, 1,
# I and L)
const CODE_LETTERS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const CODE_LENGTH = 6
const SWISS = "Suizo"
const LEAGUE = "Liga"
const KNOCKOUT = "Eliminatoria"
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

onready var Info = $Panel/Margin/Form/Columns/Info
onready var Format = $Panel/Margin/Form/Columns/Info/FormatSection
onready var Players = $Panel/Margin/Form/Columns/Players
onready var Start = $Panel/Margin/Form/Start

var organizer = true
# Whether bots come in, and how many have come, the ones taken out too
var bots = false
var bots_come = 0
var bot_delay = BOT_DELAY
var tournament = {}
var code = ""
var players = []
var pairing = SWISS
var rounds = 0
var max_players = 16
# Whether the organizer chose the rounds of a Swiss tournament, which
# otherwise follow the players who come
var rounds_chosen = false

func _ready():
    $BotTimer.connect("timeout", self, "_bot_comes")
    for row in ["Pairing", "Rounds", "MaxPlayers"]:
        Format.get_node("Rows/%s/Less" % row).connect("pressed", self, "_step", [row, -1])
        Format.get_node("Rows/%s/More" % row).connect("pressed", self, "_step", [row, 1])

# Shows a tournament just created: its name, who organizes it, its image or
# null, the clock and the Henneth Annûn rule of the rounds and of the final,
# and whether bots come in
func open(name, organizer_name, image, clocks, rules, with_bots):
    var organizer_shown = organizer_name if organizer_name else tr("Organizador")
    tournament = {"name": name, "organizer": organizer_shown, "image": image, "clocks": clocks, "rules": rules}
    code = _new_code()
    players = []
    bots = with_bots
    bots_come = 0
    _wait_for_bot()
    pairing = SWISS
    max_players = 16
    rounds_chosen = false
    _show()

func _new_code():
    randomize()
    var letters = ""

    for i in CODE_LENGTH:
        letters += CODE_LETTERS[randi() % CODE_LETTERS.length()]

    return letters

# ---- The format

func _step(row, step):
    match row:
        "Pairing":
            pairing = PAIRINGS[wrapi(PAIRINGS.find(pairing) + step, 0, PAIRINGS.size())]
            rounds_chosen = false
        "Rounds":
            rounds = int(clamp(rounds + step, 1, _most_rounds()))
            rounds_chosen = true
        "MaxPlayers":
            var index = int(clamp(MAX_PLAYERS.find(max_players) + step, 0, MAX_PLAYERS.size() - 1))
            if MAX_PLAYERS[index] >= players.size():
                max_players = MAX_PLAYERS[index]
            _wait_for_bot()
    _show()

# The rounds before the final. In a Swiss tournament about the logarithm of
# the players, so that one can be first alone; in a league one against each
# of the others, and one more to rest when they are odd; in a knockout the
# ones that halve the players until two are left
func recommended_rounds(count, system):
    match system:
        LEAGUE:
            return count if count % 2 else max(count - 1, 1)
        KNOCKOUT:
            return max(_halvings(count) - 1, 1)
    return max(_halvings(count), 1)

func _halvings(count):
    return int(ceil(log(max(count, 1)) / log(2)))

func _most_rounds():
    return max(players.size() - 1, 1)

func _hint():
    var count = players.size()
    match pairing:
        LEAGUE:
            if count % 2:
                return tr("Todos contra todos: con %d, cada uno descansa una ronda") % count
            return tr("Todos contra todos: %d rondas") % rounds
        KNOCKOUT:
            return tr("Cada ronda deja fuera a la mitad, hasta la final")
    return tr("Para %d jugadores se recomiendan %d rondas") % [count, recommended_rounds(count, SWISS)]

# ---- The players

func _remove(index):
    players.remove(index)
    _wait_for_bot()
    _show()

# The next bot comes in a while, if there is room for it
func _wait_for_bot():
    if bots and players.size() < max_players and bots_come < BOTS.size():
        if $BotTimer.is_stopped():
            $BotTimer.start(bot_delay * rand_range(0.5, 1.5))
    else:
        $BotTimer.stop()

func _bot_comes():
    if players.size() >= max_players or bots_come >= BOTS.size():
        return
    players.append(BOTS[bots_come])
    bots_come += 1
    _wait_for_bot()
    _show()
    _follow()

# Scrolls the list down to whoever has just come. The list knows its new
# height once its rows are sorted, a frame later.
func _follow():
    var scroll = Players.get_node("Scroll")
    yield(get_tree(), "idle_frame")
    scroll.scroll_vertical = int(scroll.get_v_scrollbar().max_value)

# ---- Showing it all

func _show():
    if pairing != SWISS or !rounds_chosen:
        rounds = recommended_rounds(players.size(), pairing)
    # Swiss rounds the organizer chose, with fewer players now
    elif rounds > _most_rounds():
        rounds = _most_rounds()

    var header = Info.get_node("Header")
    header.get_node("Image/Picture").texture = tournament.image
    var titles = header.get_node("Titles")
    titles.get_node("Name").text = tournament.name if tournament.name else tr("Torneo sin nombre")
    titles.get_node("Organizer").text = tr("Organiza %s") % tournament.organizer
    titles.get_node("Clocks").text = tr("Rondas de %d min · Final de %d min") % [tournament.clocks[0] / 60, tournament.clocks[1] / 60]
    titles.get_node("Rule").text = _rule()
    titles.get_node("Format").visible = !organizer
    titles.get_node("Format").text = tr("%s · %d rondas · hasta %d jugadores") % [_pairing_name(), rounds, max_players]
    Info.get_node("Code/Value").text = code
    Info.get_node("Share/Value").text = "play.cirya.me/t/" + code

    Format.visible = organizer
    _show_row("Pairing", _pairing_name(), true, true)
    var fixed = pairing != SWISS
    _show_row("Rounds", str(rounds), !fixed and rounds > 1, !fixed and rounds < _most_rounds())
    var index = MAX_PLAYERS.find(max_players)
    _show_row("MaxPlayers", str(max_players), index > 0 and MAX_PLAYERS[index - 1] >= players.size(), index < MAX_PLAYERS.size() - 1)
    Format.get_node("Rows/Rounds/Label").add_color_override("font_color", LABEL_DISABLED if fixed else LABEL_COLOR)
    Format.get_node("Hint").text = _hint()

    Players.get_node("Ribbon/Label").text = tr("Jugadores · %d / %d") % [players.size(), max_players]
    var list = Players.get_node("Scroll/List")
    for row in list.get_children():
        list.remove_child(row)
        row.queue_free()
    for i in players.size():
        var row = EntrantRow.instance()
        list.add_child(row)
        row.show_player(i + 1, players[i])
        # Nobody here is the one who looks, who organizes and does not play
        row.emphasis = "None"
        row.removable = organizer
        row.connect("removed", self, "_remove", [i])

    Start.visible = organizer
    Start.disabled = players.size() < MIN_PLAYERS
    $Panel/Margin/Form/Waiting.visible = !organizer

func _show_row(row, value, less, more):
    var node = Format.get_node("Rows/" + row)
    node.get_node("Value").text = value
    node.get_node("Less").disabled = !less
    node.get_node("More").disabled = !more

func _rule():
    var rules = tournament.rules
    if rules[0] and rules[1]:
        return tr("Henneth Annûn en todas las partidas")
    if rules[1]:
        return tr("Henneth Annûn solo en la final")
    if rules[0]:
        return tr("Henneth Annûn solo en las rondas")
    return tr("Sin Henneth Annûn")

# The name of a system of pairings as it is shown
func _pairing_name():
    match pairing:
        LEAGUE:
            return tr("Liga")
        KNOCKOUT:
            return tr("Eliminatoria")
    return tr("Suizo")
