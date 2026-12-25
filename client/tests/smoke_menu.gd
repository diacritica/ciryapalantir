extends SceneTree

# Changes the language in the first screen: its texts and the clock of the
# new game change at once, the one chosen shows in amber and is kept for the
# next time, and the names of the players stay as they are. Then the clocks
# of a new tournament, its lobby as the server would show it to its organizer
# and to a player, and Escape back to the first screen. From the client
# folder:
#
#   godot --headless --path . -s tests/smoke_menu.gd -- --profile=tests

const Spanish = preload("res://tests/Spanish.gd")

var menu
var failures = 0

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
    menu = current_scene
    var server = get_root().get_node("Server")
    var language = menu.get_node("Welcome/Language")
    var button = menu.get_node("Welcome/Panel/Margin/Form/More/JoinGameButton")
    var name = menu.get_node("CreateGame/Panel/Margin/Form/Seats/Cards/WhiteButton/Display/Label")
    var value = menu.get_node("CreateGame/Panel/Margin/Form/Config/Clock/Value")
    menu.config.clock = 0
    menu._show_config()
    name.text = "Jugar"
    var width = button.get_minimum_size().x
    var name_width = name.get_minimum_size().x

    check("it starts in Spanish", value.text == "Sin reloj" and _chosen(language) == "Spanish")

    language.get_node("English").emit_signal("pressed")
    await process_frame
    check("the buttons are in English", button.get_minimum_size().x < width)
    check("and the clock", value.text == "No clock")
    check("English shows chosen", _chosen(language) == "English")
    check("the name of a player is not translated", name.get_minimum_size().x == name_width)
    check("and it is kept", _kept(server) == "en")

    language.get_node("Spanish").emit_signal("pressed")
    await process_frame
    check("back in Spanish", button.get_minimum_size().x == width and value.text == "Sin reloj")
    check("Spanish shows chosen", _chosen(language) == "Spanish")
    check("and it is kept too", _kept(server) == "es")

    # Enter in a field of one line presses its button, only while it can be
    # pressed. The tournament is not looked for here: the button only counts
    var form = menu._join_form()
    var enter = form.get_node("EnterButton")
    var presses = [0]
    var count = func(): presses[0] += 1
    enter.pressed.disconnect(menu._on_enter_tournament_pressed)
    enter.pressed.connect(count)
    menu.get_node("JoinTournament").visible = true
    form.get_node("CodeSection/InputCode").text = "K7Q2MX"
    form.get_node("CodeSection/InputCode").text_submitted.emit("K7Q2MX")
    check("Enter without a name does nothing", presses[0] == 0)
    form.get_node("NameSection/InputName").text = "Nauta"
    menu._on_join_tournament_typed()
    form.get_node("NameSection/InputName").text_submitted.emit("Nauta")
    check("Enter with both enters the tournament", presses[0] == 1)
    enter.pressed.disconnect(count)
    enter.pressed.connect(menu._on_enter_tournament_pressed)
    menu.get_node("JoinTournament").visible = false

    # Comenzar can be pressed once both players sit, and when the other one
    # pressed it this client gets ready too. Nothing reaches a server here
    var start_game = menu.get_node("CreateGame/Panel/Margin/Form/Start")
    var state_of_match = get_root().get_node("Match")
    check("Comenzar is always there, but not to press", start_game.visible and start_game.disabled)
    state_of_match.player = 1
    server.context["player"] = 1
    var socket = server.ws
    server.ws = load("res://Socket.gd").new()
    menu._on_notification_received({"type": "PlayerJoined", "params": {"player": 1, "color": "white", "name": "Pablo"}})
    check("not with one player alone", start_game.disabled)
    menu._on_notification_received({"type": "PlayerJoined", "params": {"player": 2, "color": "black", "name": "Duna"}})
    check("with both it can be pressed", !start_game.disabled)
    menu._on_notification_received({"type": "ReadyChanged", "params": {"player": 2, "ready": true}})
    check("the other pressed it: this one is ready too", menu.ready_seats.get(1, false) and start_game.disabled)
    state_of_match.player = 0
    menu.seats = {}
    menu.ready_seats = {}
    menu.started = false
    server.ws = socket

    menu.get_node("Welcome/TournamentButton").emit_signal("pressed")
    var clocks = "CreateTournament/Panel/Margin/Form/Columns/Right/%sSection/Rows/Clock/"
    var rounds = menu.get_node(clocks % "Rounds")
    var final = menu.get_node(clocks % "Final")
    check("five minutes a round and seven the final", rounds.get_node("Value").text == "5 min" and final.get_node("Value").text == "7 min")
    final.get_node("More").emit_signal("pressed")
    rounds.get_node("Less").emit_signal("pressed")
    rounds.get_node("Less").emit_signal("pressed")
    check("each clock changes alone", rounds.get_node("Value").text == "3 min" and final.get_node("Value").text == "10 min")
    check("down to three minutes", rounds.get_node("Less").disabled and !rounds.get_node("More").disabled)

    # The lobby, with the tournament as the server would send it: e2e_tournament.gd
    # plays it against the real one
    var lobby = menu.get_node("TournamentRoom")
    menu.get_node("CreateTournament").visible = false
    lobby.visible = true
    lobby.code = "K7Q2MX"
    var rows = "Panel/Margin/Form/Columns/Info/FormatSection/Rows/"
    var rounds_value = lobby.get_node(rows + "Rounds/Value")
    var start = lobby.get_node("Panel/Margin/Form/Start")
    lobby._on_tournament_message(_tournament("TournamentStatus", 0, "SWISS", 2, 16))
    check("with the clocks of the tournament", lobby.get_node("Panel/Margin/Form/Columns/Info/Header/Titles/Clocks").text == "Rondas de 3 min · Final de 10 min")
    var organizer = lobby.get_node("Panel/Margin/Form/Columns/Info/Header/Titles/Organizer")
    check("the organizer apart, not a player", organizer.text == "Organiza nauta" and lobby.entrants().is_empty())
    check("nobody cannot start", start.visible and start.disabled)
    lobby._on_tournament_message(_tournament("EntrantJoined", 7, "SWISS", 3, 16))
    await process_frame
    await process_frame
    var scroll = lobby.get_node("Panel/Margin/Form/Columns/Players/Scroll")
    check("seven fit without scrolling", scroll.scroll_vertical == 0)
    check("Swiss for seven in three rounds", rounds_value.text == "3" and lobby.get_node(rows + "../Hint").text == "Para 7 jugadores se recomiendan 3 rondas")
    check("seven can start", !start.disabled)
    lobby._on_tournament_message(_tournament("FormatChanged", 7, "LEAGUE", 7, 16))
    check("a league of seven has seven rounds that cannot change", rounds_value.text == "7" and lobby.get_node(rows + "Rounds/More").disabled)
    lobby._on_tournament_message(_tournament("EntrantLeft", 3, "KNOCKOUT", 1, 16))
    check("three cannot start it", start.disabled)
    lobby._on_tournament_message(_tournament("EntrantJoined", 16, "KNOCKOUT", 3, 16))
    for i in 3:
        await process_frame
    var bar = scroll.get_v_scroll_bar()
    check("a full room scrolls down to the last who came", scroll.scroll_vertical > 0 and scroll.scroll_vertical >= bar.max_value - bar.page - 1)
    check("and cannot have fewer places", lobby.get_node(rows + "MaxPlayers/Less").disabled)

    # As the third player sees it
    var seen = _tournament("TournamentStatus", 6, "SWISS", 3, 16)
    seen.tournament.organizer = false
    seen.tournament.me = 3
    lobby._on_tournament_message(seen)
    var marked = []
    var list = lobby.get_node("Panel/Margin/Form/Columns/Players/Scroll/List")
    for row in list.get_children():
        if !row.is_queued_for_deletion() and row.emphasis == "Mine":
            marked.append(row.get_node("Cells/Rank").text)
    check("a player sees its row marked", marked == ["3"])
    check("and waits without the controls", !start.visible and !lobby.get_node("Panel/Margin/Form/Columns/Info/FormatSection").visible and lobby.get_node("Panel/Margin/Form/Waiting").visible)

    var escape = InputEventAction.new()
    escape.action = "ui_cancel"
    escape.pressed = true
    Input.parse_input_event(escape)
    Input.flush_buffered_events()
    # A player says it leaves the lobby before going
    await create_timer(0.5).timeout
    await process_frame
    check("Escape goes back to the first screen", current_scene != menu and current_scene.get_node("Welcome").visible)

    print("smoke menu: %d failures" % failures)
    quit(1 if failures else 0)

# The one in amber, when the other one is not
func _chosen(language):
    var amber = []

    for name in ["Spanish", "English"]:
        if language.get_node(name).get("theme_override_colors/font_color") == menu.LANGUAGE_CHOSEN:
            amber.append(name)

    return amber[0] if amber.size() == 1 else ""

func _kept(server):
    var file = ConfigFile.new()
    file.load(server._config_path())
    return file.get_value("user", "language", "")

# A message of the tournament with that many players, the first ones of the
# bots, and that format, as its organizer gets it
func _tournament(type, count, system, rounds, most):
    var entrants = []
    for i in count:
        entrants.append({"id": i + 1, "name": menu.get_node("TournamentRoom").BOTS[i]})
    var params = {}
    if type == "EntrantJoined" and count > 0:
        params = {"entrant": entrants[-1]}
    return {"type": type, "params": params, "tournament": {
        "code": "K7Q2MX", "state": "LOBBY",
        "config": {"name": "", "organizer": "nauta", "clocks": {"rounds": 180, "final": 600}, "hennethAnnun": {"rounds": false, "final": true}},
        "format": {"system": system, "rounds": rounds, "maxPlayers": most},
        "entrants": entrants, "online": [], "me": 0, "organizer": true, "rounds": [], "standings": [],
    }}
