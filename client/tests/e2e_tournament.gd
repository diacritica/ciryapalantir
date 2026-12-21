extends SceneTree

# A tournament against a real server, through the menu. Without --code it is
# its organizer: it makes it with the bot mode on, the bots of the client come
# in, the format changes on the server, a player taken out is replaced by the
# next bot, and the tournament starts. Then the screens of the tournament
# under way take the place of the lobby: it watches a game being played, goes
# back, sees the second round come with the standings of the first, and
# replays a game of the first round. With --knockout the tournament is a
# knockout instead of a league, followed to its champion in the bracket. With
# --code it is a player: a code that
# no tournament has is typed again, the right one opens the lobby with its
# own row marked, and Escape leaves it. tests/e2e.sh starts the server and
# makes the tournament of the player.

# The seconds that anything has to come from the server
const Spanish = preload("res://tests/Spanish.gd")
const PATIENCE = 20
# The seconds a round of quick bots has to end
const ROUND_PATIENCE = 120

var server
var menu
var lobby
var failures = 0
# Whether the organizer makes a knockout, and not a league
var knockout = false

func _initialize():
    await Spanish.choose(self)
    change_scene_to_file("res://menus/MainMenu.tscn")
    call_deferred("_play")

func check(label, condition):
    if !condition:
        failures += 1
        print("FAIL ", label)

func _play():
    await process_frame
    await process_frame
    server = get_root().get_node("Server")
    menu = current_scene
    lobby = menu.get_node("TournamentRoom")

    if !server.logged_in():
        await server.user_logged

    var code = _argument("--code=")
    knockout = "--knockout" in (OS.get_cmdline_args() + OS.get_cmdline_user_args())

    if code:
        await _play_as_player(code)
    else:
        await _organize()

    print("e2e tournament (%s): %d failures" % ["player" if code else "knockout" if knockout else "organizer", failures])
    quit(1 if failures else 0)

func _organize():
    # Bots that think a little, so that a round ends in a few seconds
    server.tournament_bot_think = Vector2(0.1, 0.3)
    menu.get_node("Welcome/TournamentButton").emit_signal("pressed")
    var form = "CreateTournament/Panel/Margin/Form/"
    menu.get_node(form + "Columns/Left/NameSection/Input").text = "Torneo E2E"
    menu.get_node(form + "Columns/Left/OrganizerSection/Input").text = "nauta"
    menu.get_node(form + "Columns/Right/BotsSection/Rows/BotMode").button_pressed = true
    lobby.bot_delay = 0.1
    menu.get_node(form + "CreateMargin/Create").emit_signal("pressed")

    await _until("the lobby opens", Callable(self, "_lobby_open"))
    check("with a code from the server", lobby.code.length() == 6 and server.get_tournament_code() == lobby.code)
    check("as its organizer, who does not play", lobby.is_organizer() and !lobby.is_player())
    var titles = "Panel/Margin/Form/Columns/Info/Header/Titles/"
    check("its name and organizer", lobby.get_node(titles + "Name").text == "Torneo E2E" and lobby.get_node(titles + "Organizer").text == "Organiza nauta")
    check("and the clocks chosen", lobby.get_node(titles + "Clocks").text == "Rondas de 5 min · Final de 7 min")

    await _until("five bots come in", Callable(self, "_entrants_at_least"), [5])
    var rows = "Panel/Margin/Form/Columns/Info/FormatSection/Rows/"
    lobby.get_node(rows + "MaxPlayers/Less").emit_signal("pressed")
    await _until("eight at most", Callable(self, "_format_is"), ["maxPlayers", 8])
    await _until("the bots fill it", Callable(self, "_entrants_at_least"), [8])
    check("and stop coming", lobby.get_node("BotTimer").is_stopped())

    lobby.get_node(rows + "Pairing/More").emit_signal("pressed")
    await _until("a league", Callable(self, "_format_is"), ["system", "LEAGUE"])
    check("of eight has seven rounds that cannot change", lobby.get_node(rows + "Rounds/Value").text == "7" and lobby.get_node(rows + "Rounds/More").disabled)
    if knockout:
        lobby.get_node(rows + "Pairing/More").emit_signal("pressed")
        await _until("a knockout", Callable(self, "_format_is"), ["system", "KNOCKOUT"])
        check("of eight has two rounds before the final", lobby.get_node(rows + "Rounds/Value").text == "2")

    var second = lobby.entrants()[1].name
    lobby.get_node("Panel/Margin/Form/Columns/Players/Scroll/List").get_child(1).emit_signal("removed")
    await _until("the second is taken out", Callable(self, "_without"), [second])
    await _until("and a new bot takes the place", Callable(self, "_entrants_at_least"), [8])

    lobby.get_node("Panel/Margin/Form/Start").emit_signal("pressed")
    await _until("the tournament starts", Callable(self, "_started"))
    await _until("its screens open", Callable(self, "_in_tournament"))
    if _in_tournament():
        if knockout:
            await _follow_knockout()
        else:
            await _follow()

# The organizer follows the tournament: the pairings and the standings, a
# game watched, the next round, and a game replayed
func _follow():
    var screen = current_scene
    var box = screen.organizer
    check("the view of the organizer", screen.live and screen.get_node("Organizer").visible and !screen.get_node("Views/Player").visible)
    check("four tables in play", box.get_node("Rows").get_child_count() == 4 and box.get_node("Rows").get_child(0).state == "Live")
    check("the eight players in the standings", screen.standings.get_node("Scroll/List").get_child_count() == 8)
    check("seven rounds and the final, the first in play", _steps(box).size() == 8 and _steps(box)[0].state == "Live" and _steps(box)[7].state == "Upcoming")

    box.get_node("Rows").get_child(0).emit_signal("chosen")
    await _until("it watches the game", Callable(self, "_in_game"))
    if !_in_game():
        return
    check("as a spectator of the tournament", get_root().get_node("Match").player == 0 and current_scene.get_node("UI").has_node("Tournament"))
    current_scene.get_node("UI")._back_to_menu()
    await _until("and goes back to the tournament", Callable(self, "_in_tournament"))
    if !_in_tournament():
        return

    screen = current_scene
    box = screen.organizer
    await _until("the second round comes", Callable(self, "_round_at_least"), [screen, 2], ROUND_PATIENCE)
    check("after the first", _steps(box)[0].state == "Done" and _steps(box)[1].state != "Upcoming")
    var points = 0.0
    for one in screen.standings_after(1):
        points += one.points
    check("whose four games gave their points", points >= 4.0)
    check("with the standings after it", screen.standings.get_node("Header/After").text.begins_with("tras la ronda "))

    _steps(box)[0].emit_signal("pressed")
    await process_frame
    var row = box.get_node("Rows").get_child(0)
    check("its games are over", row.state == "Done" and row.get_node("Cells/Action/Button").text == "Repetir")
    row.emit_signal("chosen")
    await _until("it replays the game", Callable(self, "_in_game"))
    if !_in_game():
        return
    await process_frame
    var ui = current_scene.get_node("UI")
    check("from its start", current_scene.has_node("Replay") and current_scene.get_node("Replay").index == 0)
    check("under the bar of the tournament", ui.has_node("TournamentReview") and "ronda 1" in ui.get_node("TournamentReview/Bar/Row/Text").text)

# The organizer follows a knockout of eight in its bracket, from the quarters
# to the champion
func _follow_knockout():
    var screen = current_scene
    var standings = screen.standings
    check("the bracket where the standings are", standings.get_node("Bracket").visible and !standings.get_node("Scroll").visible)
    check("from the quarters to the final", standings.get_node("Header/After").text == "de cuartos a la final")
    check("four tables in play, without points", screen.organizer.get_node("Rows").get_child_count() == 4 and screen.organizer.get_node("Rows").get_child(0).get_node("Cells/White/Points").text == "")
    check("two rounds and the final", _steps(screen.organizer).size() == 3)
    var cards = _cards(standings.get_node("Bracket/View"))
    check("seven matches, the quarters in play", cards.size() == 7 and cards[0].state == "Live" and cards[6].state == "Upcoming")

    await _until("the knockout ends", Callable(self, "_finished"), [], ROUND_PATIENCE * 3)
    if !_finished() or !is_instance_valid(screen):
        return
    await process_frame
    var champion = ""
    for entrant in server.tournament.entrants:
        if int(entrant.id) == int(server.tournament.get("champion", 0)):
            champion = entrant.name
    cards = _cards(standings.get_node("Bracket/View"))
    var final = cards[6]
    var winner = final.get_node("White/Name").text if final.get_node("White/Mark").visible else final.get_node("Black/Name").text
    check("the final is over", final.state == "Done")
    check("and its winner is the champion", champion != "" and winner == champion)
    check("whom the organizer is told of", screen.organizer.get_node("Footer/Note").text == "El torneo ha terminado: gana %s." % champion)
    var block = screen.organizer.get_node("Final")
    await _until("the final shows how it was won", Callable(self, "_won_by_shown"), [block])
    var shown = block.get_node("White") if block.get_node("White/Condition").visible else block.get_node("Black")
    check("under the champion", shown.get_node("Name").text == champion and shown.get_node("Condition").text.begins_with("por "))

func _won_by_shown(block):
    return is_instance_valid(block) and block.visible and (block.get_node("White/Condition").visible or block.get_node("Black/Condition").visible)

func _cards(view):
    var cards = []
    for child in view.get_children():
        if child.has_method("show_match"):
            cards.append(child)
    return cards

func _finished():
    return server.tournament.get("state", "") == "FINISHED"

func _steps(box):
    var steps = []
    for child in box.get_node("Header/Rounds").get_children():
        if child.has_method("set_state"):
            steps.append(child)
    return steps

func _in_tournament():
    return current_scene and current_scene.scene_file_path == "res://tournament/Tournament.tscn"

func _in_game():
    return current_scene and current_scene.scene_file_path == "res://Game.tscn"

func _round_at_least(screen, number):
    return is_instance_valid(screen) and screen.tournament.round >= number

func _play_as_player(code):
    var join = "JoinTournament/Panel/Margin/Form/"
    menu.get_node("Welcome/JoinTournamentButton").emit_signal("pressed")
    var input = menu.get_node(join + "CodeSection/InputCode")
    var enter = menu.get_node(join + "EnterButton")
    check("the screen to join opens", menu.get_node("JoinTournament").visible)
    check("it needs a code and a name", enter.disabled)

    _type(join + "NameSection/InputName", "garza")
    _type(join + "CodeSection/InputCode", "zzzzzz")
    check("with both it can enter", !enter.disabled)
    enter.emit_signal("pressed")
    await _until("a code that no tournament has is typed again", Callable(self, "_typed_again"))
    check("and says so", input.placeholder_text == "No hay ningún torneo con ese código" and enter.disabled)

    _type(join + "CodeSection/InputCode", code.to_lower())
    enter.emit_signal("pressed")
    await _until("the lobby opens", Callable(self, "_lobby_open"))
    await _until("as one more player", Callable(self, "_is_player"))
    check("not its organizer", !lobby.is_organizer())
    var mine = []
    for row in lobby.get_node("Panel/Margin/Form/Columns/Players/Scroll/List").get_children():
        if row.emphasis == "Mine":
            mine.append(row.get_node("Cells/Name").text)
    check("its own row is marked", mine == ["garza"])
    check("it waits for the start", lobby.get_node("Panel/Margin/Form/Waiting").text == "Esperando a que empiece el torneo…")
    check("without the controls", !lobby.get_node("Panel/Margin/Form/Columns/Info/FormatSection").visible and !lobby.get_node("Panel/Margin/Form/Start").visible)

    var escape = InputEventAction.new()
    escape.action = "ui_cancel"
    escape.pressed = true
    Input.parse_input_event(escape)
    Input.flush_buffered_events()
    for i in 30:
        await process_frame
    check("Escape goes back to the first screen", current_scene != menu and current_scene.get_node("Welcome").visible)
    check("and stops following the tournament", server.get_tournament_code() == "")

# As typing does it, with its signal
func _type(path, text):
    var input = menu.get_node(path)
    input.text = text
    input.emit_signal("text_changed", text)

# It waits a frame at least, so that it can always be waited for
func _until(label, condition, arguments = [], patience = PATIENCE):
    await process_frame
    var waited = 0.0
    while !condition.callv(arguments) and waited < patience:
        await create_timer(0.1).timeout
        waited += 0.1
    check(label, condition.callv(arguments))

func _lobby_open():
    return lobby.visible and !lobby.tournament.is_empty()

func _is_player():
    return lobby.is_player()

func _entrants_at_least(count):
    return lobby.entrants().size() >= count

func _format_is(field, value):
    return !lobby.tournament.is_empty() and lobby.tournament.format[field] == value

func _without(name):
    for entrant in lobby.entrants():
        if entrant.name == name:
            return false
    return true

func _started():
    return server.tournament.get("state", "") == "ROUNDS"

func _typed_again():
    var join = "JoinTournament/Panel/Margin/Form/"
    return menu.get_node("JoinTournament").visible and menu.get_node(join + "CodeSection/InputCode").text == ""

func _argument(prefix):
    for argument in OS.get_cmdline_args() + OS.get_cmdline_user_args():
        if argument.begins_with(prefix):
            return argument.trim_prefix(prefix)
    return ""
