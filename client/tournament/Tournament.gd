extends Control

# The screens of a tournament under way, designed in Penpot on the page
# Exploración · Torneo of Cirya DS: what the organizer sees, the pairings of
# each round and the standings, and what a player sees, its points and place,
# its game now, its games and the pairings. The tournament followed comes
# from the server as it goes, and the lobby opens this once it starts: the
# organizer and whoever only follows it get the first view, a player the
# second. Observar watches a game being played, Repetir reviews one over and
# a player goes back to its own; its next game asks it to get ready here, as
# in the lobby. With no tournament followed it shows the third of the five
# rounds of a Swiss tournament of 24, from tournament.json, to try the design,
# and the tabs at the top right, which are not in Penpot, change the view.

const PairingRow = preload("res://tournament/PairingRow.tscn")
const StandingRow = preload("res://tournament/StandingRow.tscn")
const GameRow = preload("res://tournament/GameRow.tscn")
const RoundStep = preload("res://tournament/RoundStep.tscn")
const TournamentGames = preload("res://core/TournamentGames.gd")

const ICONS = {
    "Ninquë": preload("res://assets/interface/white-icon.png"),
    "Morqua": preload("res://assets/interface/black-icon.png"),
}

const DATA = "res://tournament/tournament.json"
# What each result gives to the player with Ninquë and to the one with
# Morqua, in wins: a draw is half of one
const POINTS = {"1–0": [1.0, 0.0], "0–1": [0.0, 1.0], "½–½": [0.5, 0.5], "0–0": [0.0, 0.0]}
# The points of a win: 2 in a Swiss tournament, where a draw is 1 and resting
# a round is a win, and 1 in the others, as the server counts them
const WIN_POINTS = {"SWISS": 2.0}
# The results of the server as the pairings write them
const RESULTS = {"WHITE": "1–0", "BLACK": "0–1", "DRAW": "½–½", "NOBODY": "0–0"}
const SYSTEMS = {"SWISS": "sistema suizo", "LEAGUE": "liga", "KNOCKOUT": "eliminatoria"}

# The line between two rounds, before a round played or in play, and before
# one still to come
const LINK_PLAYED = Color(1, 0.690196, 0.258824)
const LINK_AHEAD = Color(0.482353, 0.223529, 0.039216)

onready var Server = get_node("/root/Server")
onready var Match = get_node("/root/Match")
onready var organizer = $Organizer/Pairings/Margin/Box
onready var standings = $Organizer/Standings/Margin/Box
onready var mine = $Player/Mine/Margin/Box
onready var pairings = $Player/Pairings/Margin/Box

# Whether it shows the tournament followed, or the one of the file
var live = false
# The name, the rounds before the final, the minutes of a round, the round
# in play, the name of the player who looks ("" for nobody) and the steps on
# the line of rounds: the final is one more after the rounds
var tournament
# Each game: round, table, white, black, state (Live, Done or Waiting), the
# result when it is over, the moves while it is played, and its room
var games = []
var players = []
# The round on show in each panel of pairings, null for the one in play
var shown = {}
# The room of the game opening, "" until one is chosen
var opening = ""
# The room of the last game this player was asked to get ready for
var ready_room = ""


func _ready():
    live = Server.get_tournament_code() != "" and !Server.tournament.empty()
    $Views/Organizer.connect("pressed", self, "_show_view", [true])
    $Views/Player.connect("pressed", self, "_show_view", [false])
    $Views/Back.connect("pressed", self, "_back")
    pairings.get_node("Header/TabsMargin/Tabs/Pairings").connect("pressed", self, "_show_tab", [true])
    pairings.get_node("Header/TabsMargin/Tabs/Standings").connect("pressed", self, "_show_tab", [false])
    mine.get_node("Back").connect("pressed", self, "_watch_mine")
    Server.connect("tournament_message", self, "_on_tournament_message")
    Server.connect("notification_received", self, "_on_notification")
    # Names of players are not translated
    for label in [mine.get_node("Now/Box/Game"), $Title]:
        label.set_message_translation(false)

    _load()
    _show()
    # The tabs try the design; live, each one sees its own view
    $Views/Organizer.visible = !live
    $Views/Player.visible = !live
    $Views/Back.text = tr("Salir del torneo") if live else tr("Volver al menú")
    _show_view(!live or tournament.me == "")
    _get_ready()


func _load():
    games = []
    players = []
    if live:
        _from_server(Server.tournament)
        return
    var file = File.new()
    file.open(DATA, File.READ)
    tournament = parse_json(file.get_as_text())
    file.close()
    tournament.steps = tournament.rounds
    tournament.system = "SWISS"
    for one in tournament.games:
        games.append(_game(one))
    for game in games:
        for name in [game.white, game.black]:
            if not name in players:
                players.append(name)


func _game(one):
    var game = {"round": int(one[0]), "table": int(one[1]), "white": one[2], "black": one[3], "result": "", "moves": 0, "room": ""}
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


# The tournament of the server in the shape of the file: the final is the
# round after the last one
func _from_server(data):
    var rounds = int(data.format.rounds)
    tournament = {
        "name": data.config.name if data.config.name else tr("Torneo sin nombre"),
        "rounds": rounds,
        "minutes": int(data.config.clocks.rounds) / 60,
        "me": TournamentGames.name_of(data, data.me) if int(data.get("me", 0)) else "",
        "system": data.format.system,
        "steps": rounds + (1 if data.get("final") else 0),
        "round": 1,
        "byes": [],
    }
    for entrant in data.entrants:
        players.append(entrant.name)
    for round_data in data.get("rounds", []):
        for id in round_data.get("byes", []):
            tournament.byes.append({"round": int(round_data.number), "name": TournamentGames.name_of(data, id)})
    for one in TournamentGames.games(data):
        var number = int(one.round) if int(one.round) > 0 else rounds + 1
        games.append({
            "round": number, "table": int(one.table),
            "white": TournamentGames.name_of(data, one.white), "black": TournamentGames.name_of(data, one.black),
            "state": "Done" if one.result != "" else "Live", "result": RESULTS.get(one.result, ""),
            "moves": 0, "room": one.get("room", ""),
        })
        tournament.round = max(tournament.round, number)


# ---- The numbers

# The points of each player from the games over before that round, and from
# the rounds it rested in a Swiss tournament
func points_before(round_number):
    var win = WIN_POINTS.get(tournament.system, 1.0)
    var points = {}
    for name in players:
        points[name] = 0.0
    for game in games:
        if game.round < round_number and game.round <= tournament.rounds and game.state == "Done":
            points[game.white] += POINTS[game.result][0] * win
            points[game.black] += POINTS[game.result][1] * win
    if tournament.system == "SWISS":
        for bye in tournament.get("byes", []):
            if bye.round < round_number and points.has(bye.name):
                points[bye.name] += win
    return points


# The players in order after a round: by points, then by Buchholz, the points
# of their opponents, and by name. Tied players share their place. Live, the
# server has them already, with every game over
func standings_after(round_number):
    var order = []
    if live:
        for one in Server.tournament.get("standings", []):
            order.append({"name": one.name, "points": float(one.points), "tiebreak": float(one.tiebreak)})
    else:
        var points = points_before(round_number + 1)
        var tiebreak = {}
        for name in players:
            tiebreak[name] = 0.0
        for game in games:
            if game.round <= round_number and game.state == "Done":
                tiebreak[game.white] += points[game.black]
                tiebreak[game.black] += points[game.white]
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


# Played, in play or still to come, from its games
func state_of(round_number):
    var round_games = games_of(round_number)
    if round_games.empty():
        return "Upcoming"
    for game in round_games:
        if game.state != "Done":
            return "Live"
    return "Done"


# The round after which the standings are, the last one over
func last_over():
    var last = 0
    for number in range(1, tournament.rounds + 1):
        if state_of(number) == "Done":
            last = number
    return last


# ---- Showing it all

func _show():
    $Title.text = tournament.name
    var system = tr(SYSTEMS.get(tournament.system, ""))
    $Facts.text = tr("%d jugadores · %s a %d rondas · %d minutos por jugador") % [players.size(), system, tournament.rounds, tournament.minutes]
    _show_round(organizer, shown.get(organizer, tournament.round), false)
    _show_round(pairings, shown.get(pairings, tournament.round), true)
    for list in [standings.get_node("Scroll/List"), pairings.get_node("Standings/Scroll/List")]:
        for child in list.get_children():
            list.remove_child(child)
            child.queue_free()
    _fill_standings(standings.get_node("Scroll/List"), false)
    _fill_standings(pairings.get_node("Standings/Scroll/List"), true)
    var over = last_over() if live else tournament.round - 1
    var after = tr("tras la ronda %d") % over if over else tr("antes de la primera ronda")
    standings.get_node("Header/After").text = after
    mine.get_node("Header/After").text = after
    standings.get_node("Footer/Note").text = tr("%d jugadores · desliza para ver el resto") % players.size()
    if tournament.me != "":
        _fill_mine()


func _on_tournament_message(message):
    if !live or message.type == "Error":
        return
    var before = tournament.round
    _load()
    # A panel on the round that was in play follows it to the next one
    for panel in shown.keys():
        if shown[panel] == before:
            shown.erase(panel)
    _show()
    _get_ready()


# ---- The pairings

# The pairings of a round in a panel, with the line of rounds over them. For a
# player their own game is marked, and its action takes them back to it.
func _show_round(panel, round_number, for_player):
    if round_number != tournament.round:
        shown[panel] = round_number
    else:
        shown.erase(panel)
    var line = panel.get_node("Header/Rounds")
    for child in line.get_children():
        line.remove_child(child)
        child.queue_free()
    for number in range(1, tournament.steps + 1):
        if number > 1:
            line.add_child(_link(number <= tournament.round))
        var step = RoundStep.instance()
        step.number = number
        step.state = state_of(number) if live else "Done" if number < tournament.round else "Live" if number == tournament.round else "Upcoming"
        step.selected = number == round_number
        step.connect("pressed", self, "_show_round", [panel, number, for_player])
        line.add_child(step)
        # The final has a letter, not a number
        if number > tournament.rounds:
            step.get_node("Number").text = "F"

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
        row.show_game(game.table, game.white, half(points.get(game.white, 0.0)), game.black, half(points.get(game.black, 0.0)), game.result, game.moves)
        if is_mine and game.state == "Live":
            row.name_action(tr("Volver"))
        row.connect("chosen", self, "_watch", [game])
        counts[game.state] += 1

    if for_player:
        var next = tr("Cuando acabe la ronda %d verás aquí tu cruce de la ronda %d.") % [tournament.round, tournament.round + 1]
        panel.get_node("Footer/Note").text = next if tournament.round < tournament.rounds else ""
        return
    var parts = []
    if counts.Live:
        parts.append(tr("%d en juego") % counts.Live)
    if counts.Done:
        parts.append(tr("%d terminadas") % counts.Done)
    if counts.Waiting:
        parts.append(tr("%d por empezar") % counts.Waiting)
    panel.get_node("Header/Summary").text = " · ".join(parts)
    # The next round waits for the games of the one in play, whichever is on show
    var still = 0
    for game in games_of(tournament.round):
        if game.state != "Done":
            still += 1
    var next = panel.get_node("Footer/Next")
    var note = panel.get_node("Footer/Note")
    if live:
        # The server pairs each round once the one before is over
        next.visible = false
        note.text = _what_comes(still)
        return
    next.text = tr("Emparejar ronda %d") % (tournament.round + 1)
    next.disabled = still > 0
    note.text = tr("La ronda %d se empareja cuando acaben las %d partidas que faltan.") % [tournament.round + 1, still] if still else ""


# What the organizer waits for, live
func _what_comes(still):
    var data = Server.tournament
    if data.state == "FINISHED":
        var champion = TournamentGames.name_of(data, data.get("champion", 0))
        return tr("El torneo ha terminado: gana %s.") % champion if champion else tr("El torneo ha terminado sin campeón.")
    if !still:
        return ""
    if tournament.round > tournament.rounds:
        return tr("Se juega la final.")
    if tournament.round == tournament.rounds:
        return tr("La final empieza cuando acaben las %d partidas que faltan.") % still
    return tr("La ronda %d empieza cuando acaben las %d partidas que faltan.") % [tournament.round + 1, still]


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


# The game of the player in the round in play, or null: it may rest, or be
# out of a knockout
func my_game_now():
    for game in games_of(tournament.round):
        if tournament.me in [game.white, game.black]:
            return game
    return null


func _fill_mine():
    var me = tournament.me
    var order = standings_after(tournament.round - 1)
    var tied = 0
    var place = {"rank": order.size(), "points": 0.0}
    for one in order:
        if one.name == me:
            place = one
    for one in order:
        if one.rank == place.rank:
            tied += 1
    mine.get_node("Figures/Points/Value").text = half(place.points)
    mine.get_node("Figures/Points/Caption").text = tr("punto") if place.points == 1 else tr("puntos")
    mine.get_node("Figures/Rank/Value").text = "%d.º" % place.rank
    mine.get_node("Figures/Rank/Caption").text = (tr("de %d, empatado") if tied > 1 else tr("de %d")) % players.size()

    var final = tournament.round > tournament.rounds
    mine.get_node("NowRibbon/Label").text = tr("Ahora · final") if final else tr("Ahora · ronda %d") % tournament.round
    var game = my_game_now()
    mine.get_node("Now/Box/State").visible = game != null
    mine.get_node("Now/Box/Side").visible = game != null
    mine.get_node("Back").visible = game != null and game.state == "Live"
    if game == null:
        mine.get_node("Now/Box/Game").text = tr("No juegas esta ronda")
    else:
        var other = game.black if game.white == me else game.white
        var side = "Ninquë" if game.white == me else "Morqua"
        mine.get_node("Now/Box/State/Status").state = game.state
        mine.get_node("Now/Box/State/Moves").text = tr("jugada %d") % game.moves if game.state == "Live" and game.moves else ""
        mine.get_node("Now/Box/Game").text = tr("Mesa %d · contra %s") % [game.table, other]
        mine.get_node("Now/Box/Side/Icon").texture = ICONS[side]
        mine.get_node("Now/Box/Side/Label").text = tr("Juegas con %s") % side

    var list = mine.get_node("Games")
    for child in list.get_children():
        list.remove_child(child)
        child.queue_free()
    for played in games:
        if played.state != "Done" or not me in [played.white, played.black]:
            continue
        var row = GameRow.instance()
        var won = POINTS[played.result][0 if played.white == me else 1]
        row.result = "Win" if won == 1 else "Draw" if won == 0.5 else "Loss"
        list.add_child(row)
        row.show_game(played.round, "Ninquë" if played.white == me else "Morqua", played.black if played.white == me else played.white, played.result)
        if played.round > tournament.rounds:
            row.get_node("Cells/Round").text = "F"
        row.connect("chosen", self, "_watch", [played])
    var later = range(tournament.round + 1, tournament.rounds + 1)
    var words = []
    for number in later:
        words.append(str(number))
    var note = ""
    if later.size() == 1:
        note = tr("La ronda %s aparecerá aquí al jugarse.") % words[0]
    elif later.size() > 1:
        note = tr("Las rondas %s y %s aparecerán aquí al jugarse.") % [", ".join(words.slice(0, words.size() - 2)), words[-1]]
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


func _watch_mine():
    var game = my_game_now()
    if game:
        _watch(game)


# A game of the tournament: its own for the player, the seat taken again, and
# any other to watch, in play or to review once over. The game opens once its
# room says it has started. Without a tournament, the demo stands in for it
func _watch(game):
    if !live:
        Match.start_demo()
        get_tree().change_scene("res://Game.tscn")
        return
    if !game.room or opening or has_node("ReadyDialog"):
        return
    var seat = 0
    if game.state == "Live" and tournament.me in [game.white, game.black]:
        seat = 1 if game.white == tournament.me else 2
    opening = game.room
    Server.leave_room()
    Match.sandbox = false
    Match.demo = false
    Match.player = seat
    if seat:
        Server.take_seat(game.room, seat)
    Server.join_room(game.room)


# The next game of this player asks it to get ready, once for each game
func _get_ready():
    if !live or opening:
        return
    var game = TournamentGames.open_game(Server.tournament)
    if game == null or game.room == ready_room:
        return
    ready_room = game.room
    opening = game.room
    var dialog = load("res://ui/ReadyDialog.gd").call_to(self, Server.tournament, game)
    dialog.connect("expired", self, "_on_ready_expired")


# The minute ran out: the game is over, and so is its room
func _on_ready_expired():
    opening = ""
    Server.leave_room()


# The game chosen, or the one to get ready for, has started or is over
func _on_notification(message):
    if !opening:
        return
    if TournamentGames.opens(message):
        get_tree().change_scene("res://Game.tscn")
    # Watched while its players got ready, and nobody did: there is nothing
    # to see
    elif message.type == "GameFinished" and !has_node("ReadyDialog"):
        opening = ""
        Server.leave_room()


# Escape leaves the trial of the design, but never a tournament, which takes
# its button: the bots of an organizer would go with it
func _unhandled_input(event):
    if event.is_action_pressed("ui_cancel") and !live:
        get_tree().set_input_as_handled()
        _back()


# Live, out of the tournament: a player waiting for its next game will not
# be called to it, and the bots of the organizer go
func _back():
    if live:
        Server.leave_room()
        Server.leave_tournament()
    get_tree().change_scene("res://menus/MainMenu.tscn")
