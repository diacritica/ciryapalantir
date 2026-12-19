extends SceneTree

# A tournament against a real server, through the menu. Without --code it is
# its organizer: it makes it with the bot mode on, the bots of the client come
# in, the format changes on the server, a player taken out is replaced by the
# next bot, and the tournament starts. With --code it is a player: a code that
# no tournament has is typed again, the right one opens the lobby with its
# own row marked, and Escape leaves it. tests/e2e.sh starts the server and
# makes the tournament of the player.

# The seconds that anything has to come from the server
const PATIENCE = 20

var server
var menu
var lobby
var failures = 0

func _initialize():
    TranslationServer.set_locale("es")
    change_scene("res://menus/MainMenu.tscn")
    call_deferred("_play")

func check(label, condition):
    if !condition:
        failures += 1
        print("FAIL ", label)

func _play():
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    server = get_root().get_node("Server")
    menu = current_scene
    lobby = menu.get_node("TournamentRoom")

    if !server.logged_in():
        yield(server, "user_logged")

    var code = _argument("--code=")

    if code:
        yield(_play_as_player(code), "completed")
    else:
        yield(_organize(), "completed")

    print("e2e tournament (%s): %d failures" % ["player" if code else "organizer", failures])
    quit(1 if failures else 0)

func _organize():
    menu.get_node("Welcome/TournamentButton").emit_signal("pressed")
    var form = "CreateTournament/Panel/Margin/Form/"
    menu.get_node(form + "Columns/Left/NameSection/Input").text = "Torneo E2E"
    menu.get_node(form + "Columns/Left/OrganizerSection/Input").text = "nauta"
    menu.get_node(form + "Columns/Right/BotsSection/Rows/BotMode").pressed = true
    lobby.bot_delay = 0.1
    menu.get_node(form + "CreateMargin/Create").emit_signal("pressed")

    yield(_until("the lobby opens", funcref(self, "_lobby_open")), "completed")
    check("with a code from the server", lobby.code.length() == 6 and server.get_tournament_code() == lobby.code)
    check("as its organizer, who does not play", lobby.is_organizer() and !lobby.is_player())
    var titles = "Panel/Margin/Form/Columns/Info/Header/Titles/"
    check("its name and organizer", lobby.get_node(titles + "Name").text == "Torneo E2E" and lobby.get_node(titles + "Organizer").text == "Organiza nauta")
    check("and the clocks chosen", lobby.get_node(titles + "Clocks").text == "Rondas de 5 min · Final de 7 min")

    yield(_until("five bots come in", funcref(self, "_entrants_at_least"), [5]), "completed")
    var rows = "Panel/Margin/Form/Columns/Info/FormatSection/Rows/"
    lobby.get_node(rows + "MaxPlayers/Less").emit_signal("pressed")
    yield(_until("eight at most", funcref(self, "_format_is"), ["maxPlayers", 8]), "completed")
    yield(_until("the bots fill it", funcref(self, "_entrants_at_least"), [8]), "completed")
    check("and stop coming", lobby.get_node("BotTimer").is_stopped())

    lobby.get_node(rows + "Pairing/More").emit_signal("pressed")
    yield(_until("a league", funcref(self, "_format_is"), ["system", "LEAGUE"]), "completed")
    check("of eight has seven rounds that cannot change", lobby.get_node(rows + "Rounds/Value").text == "7" and lobby.get_node(rows + "Rounds/More").disabled)

    var second = lobby.entrants()[1].name
    lobby.get_node("Panel/Margin/Form/Columns/Players/Scroll/List").get_child(1).emit_signal("removed")
    yield(_until("the second is taken out", funcref(self, "_without"), [second]), "completed")
    yield(_until("and a new bot takes the place", funcref(self, "_entrants_at_least"), [8]), "completed")

    lobby.get_node("Panel/Margin/Form/Start").emit_signal("pressed")
    yield(_until("the tournament starts", funcref(self, "_started")), "completed")
    check("the lobby says so", lobby.get_node("Panel/Margin/Form/Waiting").visible and lobby.get_node("Panel/Margin/Form/Waiting").text == "El torneo ha empezado")
    check("and cannot change any more", !lobby.get_node("Panel/Margin/Form/Columns/Info/FormatSection").visible and !lobby.get_node("Panel/Margin/Form/Start").visible)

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
    yield(_until("a code that no tournament has is typed again", funcref(self, "_typed_again")), "completed")
    check("and says so", input.placeholder_text == "No hay ningún torneo con ese código" and enter.disabled)

    _type(join + "CodeSection/InputCode", code.to_lower())
    enter.emit_signal("pressed")
    yield(_until("the lobby opens", funcref(self, "_lobby_open")), "completed")
    yield(_until("as one more player", funcref(self, "_is_player")), "completed")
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
        yield(self, "idle_frame")
    check("Escape goes back to the first screen", current_scene != menu and current_scene.get_node("Welcome").visible)
    check("and stops following the tournament", server.get_tournament_code() == "")

# As typing does it, with its signal
func _type(path, text):
    var input = menu.get_node(path)
    input.text = text
    input.emit_signal("text_changed", text)

# It waits a frame at least, so that it can always be waited for
func _until(label, condition, arguments = []):
    yield(self, "idle_frame")
    var waited = 0.0
    while !condition.call_funcv(arguments) and waited < PATIENCE:
        yield(create_timer(0.1), "timeout")
        waited += 0.1
    check(label, condition.call_funcv(arguments))

func _lobby_open():
    return lobby.visible and !lobby.tournament.empty()

func _is_player():
    return lobby.is_player()

func _entrants_at_least(count):
    return lobby.entrants().size() >= count

func _format_is(field, value):
    return !lobby.tournament.empty() and lobby.tournament.format[field] == value

func _without(name):
    for entrant in lobby.entrants():
        if entrant.name == name:
            return false
    return true

func _started():
    return lobby.tournament.get("state", "") == "ROUNDS"

func _typed_again():
    var join = "JoinTournament/Panel/Margin/Form/"
    return menu.get_node("JoinTournament").visible and menu.get_node(join + "CodeSection/InputCode").text == ""

func _argument(prefix):
    for argument in OS.get_cmdline_args():
        if argument.begins_with(prefix):
            return argument.trim_prefix(prefix)
    return ""
