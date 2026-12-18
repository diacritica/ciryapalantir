extends SceneTree

# Changes the language in the first screen: its texts and the clock of the
# new game change at once, the one chosen shows in amber and is kept for the
# next time, and the names of the players stay as they are. Then the clocks
# of a new tournament, and Escape back to the first screen. From the client
# folder:
#
#   godot --no-window --path . -s tests/smoke_menu.gd -- --profile=tests

var menu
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
    yield(self, "idle_frame")
    check("the buttons are in English", button.get_minimum_size().x < width)
    check("and the clock", value.text == "No clock")
    check("English shows chosen", _chosen(language) == "English")
    check("the name of a player is not translated", name.get_minimum_size().x == name_width)
    check("and it is kept", _kept(server) == "en")

    language.get_node("Spanish").emit_signal("pressed")
    yield(self, "idle_frame")
    check("back in Spanish", button.get_minimum_size().x == width and value.text == "Sin reloj")
    check("Spanish shows chosen", _chosen(language) == "Spanish")
    check("and it is kept too", _kept(server) == "es")

    menu.get_node("Welcome/TournamentButton").emit_signal("pressed")
    var clocks = "CreateTournament/Panel/Margin/Form/%sSection/Rows/Clock/"
    var rounds = menu.get_node(clocks % "Rounds")
    var final = menu.get_node(clocks % "Final")
    check("five minutes a round and seven the final", rounds.get_node("Value").text == "5 min" and final.get_node("Value").text == "7 min")
    final.get_node("More").emit_signal("pressed")
    rounds.get_node("Less").emit_signal("pressed")
    rounds.get_node("Less").emit_signal("pressed")
    check("each clock changes alone", rounds.get_node("Value").text == "3 min" and final.get_node("Value").text == "10 min")
    check("down to three minutes", rounds.get_node("Less").disabled and !rounds.get_node("More").disabled)

    var escape = InputEventAction.new()
    escape.action = "ui_cancel"
    escape.pressed = true
    Input.parse_input_event(escape)
    Input.flush_buffered_events()
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    check("Escape goes back to the first screen", current_scene != menu and current_scene.get_node("Welcome").visible)

    print("smoke menu: %d failures" % failures)
    quit(1 if failures else 0)

# The one in amber, when the other one is not
func _chosen(language):
    var amber = []

    for name in ["Spanish", "English"]:
        if language.get_node(name).get("custom_colors/font_color") == menu.LANGUAGE_CHOSEN:
            amber.append(name)

    return amber[0] if amber.size() == 1 else ""

func _kept(server):
    var file = ConfigFile.new()
    file.load(server._config_path())
    return file.get_value("user", "language", "")
