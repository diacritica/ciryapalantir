extends Control

# A test of the screens of a tournament designed in Penpot, on the page
# Exploración · Torneo of Cirya DS: what the organizer sees and what a player
# sees, in the third of the five rounds of a Swiss tournament of 24. The games
# come from tournament.json; the points, the standings and the pairings on
# show are worked out here. Watching a game and seeing it again open the demo
# for now, and the tabs at the top right, which are not in Penpot, change the
# view.

const PairingRow = preload("res://tournament/PairingRow.tscn")
const StandingRow = preload("res://tournament/StandingRow.tscn")
const GameRow = preload("res://tournament/GameRow.tscn")
const RoundStep = preload("res://tournament/RoundStep.tscn")

const ICONS = {
    "Ninquë": preload("res://assets/interface/white-icon.png"),
    "Morqua": preload("res://assets/interface/black-icon.png"),
}

const DATA = "res://tournament/tournament.json"
# What each result gives to the player with Ninquë and to the one with Morqua
const POINTS = {"1–0": [1.0, 0.0], "0–1": [0.0, 1.0], "½–½": [0.5, 0.5]}

# The line between two rounds, before a round played or in play, and before
# one still to come
const LINK_PLAYED = Color(1, 0.690196, 0.258824)
const LINK_AHEAD = Color(0.482353, 0.223529, 0.039216)

var tournament
# Each game: round, table, white, black, state (Live, Done or Waiting), the
# result when it is over and the moves while it is played
var games = []
var players = []

onready var organizer = $Organizer/Pairings/Margin/Box
onready var standings = $Organizer/Standings/Margin/Box
onready var mine = $Player/Mine/Margin/Box
onready var pairings = $Player/Pairings/Margin/Box


func _ready():
    var file = File.new()
    file.open(DATA, File.READ)
    tournament = parse_json(file.get_as_text())
    file.close()
    for one in tournament.games:
        games.append(_game(one))
    for game in games:
        for name in [game.white, game.black]:
            if not name in players:
                players.append(name)

    $Title.text = tournament.name
    $Facts.text = "%d jugadores · sistema suizo a %d rondas · %d minutos por jugador" % [players.size(), tournament.rounds, tournament.minutes]
    $Views/Organizer.connect("pressed", self, "_show_view", [true])
    $Views/Player.connect("pressed", self, "_show_view", [false])
    $Views/Back.connect("pressed", self, "_back")
    pairings.get_node("Header/TabsMargin/Tabs/Pairings").connect("pressed", self, "_show_tab", [true])
    pairings.get_node("Header/TabsMargin/Tabs/Standings").connect("pressed", self, "_show_tab", [false])
    mine.get_node("Back").connect("pressed", self, "_watch")

    _show_round(organizer, tournament.round, false)
    _show_round(pairings, tournament.round, true)
    _fill_standings(standings.get_node("Scroll/List"), false)
    _fill_standings(pairings.get_node("Standings/Scroll/List"), true)
    _fill_mine()
    var after = "tras la ronda %d" % (tournament.round - 1)
    standings.get_node("Header/After").text = after
    mine.get_node("Header/After").text = after
    standings.get_node("Footer/Note").text = "%d jugadores · desliza para ver el resto" % players.size()
    _show_view(true)


func _game(one):
    var game = {"round": int(one[0]), "table": int(one[1]), "white": one[2], "black": one[3], "result": "", "moves": 0}
    var result = one[4]
    if result.begins_with("live"):
        game.state = "Live"
        game.moves = int(result.split(" ")[1])
    elif result == "waiting":
        game.state = "Waiting"
    else:
        game.state = "Done"
        game.result = result
    return game


# ---- The numbers

# The points of each player from the games over before that round
func points_before(round_number):
    var points = {}
    for name in players:
        points[name] = 0.0
    for game in games:
        if game.round < round_number and game.state == "Done":
            points[game.white] += POINTS[game.result][0]
            points[game.black] += POINTS[game.result][1]
    return points


# The players in order after a round: by points, then by Buchholz, the points
# of their opponents, and by name. Tied players share their place.
func standings_after(round_number):
    var points = points_before(round_number + 1)
    var tiebreak = {}
    for name in players:
        tiebreak[name] = 0.0
    for game in games:
        if game.round <= round_number and game.state == "Done":
            tiebreak[game.white] += points[game.black]
            tiebreak[game.black] += points[game.white]
    var order = []
    for name in players:
        order.append({"name": name, "points": points[name], "tiebreak": tiebreak[name]})
    order.sort_custom(self, "_ahead")
    for i in order.size():
        var one = order[i]
        var before = order[i - 1] if i else null
        one.rank = before.rank if before and before.points == one.points and before.tiebreak == one.tiebreak else i + 1
    return order


func _ahead(one, other):
    if one.points != other.points:
        return one.points > other.points
    if one.tiebreak != other.tiebreak:
        return one.tiebreak > other.tiebreak
    return one.name < other.name


# 1½, ½ or 2: points as the pairings write them
static func half(value):
    var whole = int(floor(value))
    if value == whole:
        return str(whole)
    return (str(whole) if whole else "") + "½"


func games_of(round_number):
    var found = []
    for game in games:
        if game.round == round_number:
            found.append(game)
    return found


# ---- The pairings

# The pairings of a round in a panel, with the line of rounds over them. For a
# player their own game is marked, and its action takes them back to it.
func _show_round(panel, round_number, for_player):
    var line = panel.get_node("Header/Rounds")
    for child in line.get_children():
        line.remove_child(child)
        child.queue_free()
    for number in range(1, tournament.rounds + 1):
        if number > 1:
            line.add_child(_link(number <= tournament.round))
        var step = RoundStep.instance()
        step.number = number
        step.state = "Done" if number < tournament.round else "Live" if number == tournament.round else "Upcoming"
        step.selected = number == round_number
        step.connect("pressed", self, "_show_round", [panel, number, for_player])
        line.add_child(step)

    var rows = panel.get_node("Pairings/Rows" if for_player else "Rows")
    for child in rows.get_children():
        rows.remove_child(child)
        child.queue_free()
    var points = points_before(round_number)
    var counts = {"Live": 0, "Done": 0, "Waiting": 0}
    for game in games_of(round_number):
        var row = PairingRow.instance()
        var is_mine = for_player and tournament.me in [game.white, game.black]
        row.state = game.state
        row.emphasis = "Mine" if is_mine else "None"
        rows.add_child(row)
        row.show_game(game.table, game.white, half(points[game.white]), game.black, half(points[game.black]), game.result, game.moves)
        if is_mine and game.state == "Live":
            row.name_action("Volver")
        row.connect("chosen", self, "_watch")
        counts[game.state] += 1

    if for_player:
        var next = "Cuando acabe la ronda %d verás aquí tu cruce de la ronda %d." % [tournament.round, tournament.round + 1]
        panel.get_node("Footer/Note").text = next if tournament.round < tournament.rounds else ""
        return
    var parts = []
    for state in [["Live", "en juego"], ["Done", "terminadas"], ["Waiting", "por empezar"]]:
        if counts[state[0]]:
            parts.append("%d %s" % [counts[state[0]], state[1]])
    panel.get_node("Header/Summary").text = " · ".join(parts)
    # The next round waits for the games of the one in play, whichever is on show
    var still = 0
    for game in games_of(tournament.round):
        if game.state != "Done":
            still += 1
    panel.get_node("Footer/Next").text = "Emparejar ronda %d" % (tournament.round + 1)
    panel.get_node("Footer/Next").disabled = still > 0
    panel.get_node("Footer/Note").text = "La ronda %d se empareja cuando acaben las %d partidas que faltan." % [tournament.round + 1, still] if still else ""


func _link(played):
    var link = Control.new()
    link.rect_min_size = Vector2(18, 48)
    link.mouse_filter = MOUSE_FILTER_IGNORE
    var line = ColorRect.new()
    line.rect_position = Vector2(0, 23)
    line.rect_size = Vector2(18, 1)
    line.color = LINK_PLAYED if played else LINK_AHEAD
    line.mouse_filter = MOUSE_FILTER_IGNORE
    link.add_child(line)
    return link


# ---- The standings and the player

func _fill_standings(list, for_player):
    for one in standings_after(tournament.round - 1):
        var row = StandingRow.instance()
        row.emphasis = "Mine" if for_player and one.name == tournament.me else "None"
        list.add_child(row)
        row.show_player(one.rank, one.name, half(one.points), half(one.tiebreak))


func _fill_mine():
    var me = tournament.me
    var order = standings_after(tournament.round - 1)
    var tied = 0
    var place
    for one in order:
        if one.name == me:
            place = one
    for one in order:
        if one.rank == place.rank:
            tied += 1
    mine.get_node("Figures/Points/Value").text = half(place.points)
    mine.get_node("Figures/Points/Caption").text = "punto" if place.points == 1 else "puntos"
    mine.get_node("Figures/Rank/Value").text = "%d.º" % place.rank
    mine.get_node("Figures/Rank/Caption").text = "de %d%s" % [players.size(), ", empatado" if tied > 1 else ""]

    mine.get_node("NowRibbon/Label").text = "Ahora · ronda %d" % tournament.round
    for game in games_of(tournament.round):
        if me in [game.white, game.black]:
            var other = game.black if game.white == me else game.white
            var side = "Ninquë" if game.white == me else "Morqua"
            mine.get_node("Now/Box/State/Status").state = game.state
            mine.get_node("Now/Box/State/Moves").text = "jugada %d" % game.moves if game.state == "Live" else ""
            mine.get_node("Now/Box/Game").text = "Mesa %d · contra %s" % [game.table, other]
            mine.get_node("Now/Box/Side/Icon").texture = ICONS[side]
            mine.get_node("Now/Box/Side/Label").text = "Juegas con %s" % side
            mine.get_node("Back").visible = game.state == "Live"

    var list = mine.get_node("Games")
    for game in games:
        if game.state != "Done" or not me in [game.white, game.black]:
            continue
        var row = GameRow.instance()
        var won = POINTS[game.result][0 if game.white == me else 1]
        row.result = "Win" if won == 1 else "Draw" if won == 0.5 else "Loss"
        list.add_child(row)
        row.show_game(game.round, "Ninquë" if game.white == me else "Morqua", game.black if game.white == me else game.white, game.result)
        row.connect("chosen", self, "_watch")
    var later = range(tournament.round + 1, tournament.rounds + 1)
    var words = []
    for number in later:
        words.append(str(number))
    var note = ""
    if later.size() == 1:
        note = "La ronda %s aparecerá aquí al jugarse." % words[0]
    elif later.size() > 1:
        note = "Las rondas %s y %s aparecerán aquí al jugarse." % [", ".join(words.slice(0, words.size() - 2)), words[-1]]
    mine.get_node("Later/Label").text = note


# ---- Moving around

func _show_view(for_organizer):
    $Organizer.visible = for_organizer
    $Player.visible = not for_organizer
    $Views/Organizer.selected = for_organizer
    $Views/Player.selected = not for_organizer


func _show_tab(show_pairings):
    pairings.get_node("Pairings").visible = show_pairings
    pairings.get_node("Standings").visible = not show_pairings
    pairings.get_node("Header/TabsMargin/Tabs/Pairings").selected = show_pairings
    pairings.get_node("Header/TabsMargin/Tabs/Standings").selected = not show_pairings
    # The rounds belong to the pairings
    pairings.get_node("Header/Rounds").visible = show_pairings
    pairings.get_node("Header/RoundsLabel").visible = show_pairings


# Watching a game, going back to it and seeing it again: the demo stands in
# for all three until there are tournaments on the server
func _watch():
    Match.start_demo()
    get_tree().change_scene("res://Game.tscn")


func _back():
    get_tree().change_scene("res://menus/MainMenu.tscn")
