extends SceneTree

# Changes the language in the first screen: its texts and the clock of the
# new game change at once, the one chosen shows in amber and is kept for the
# next time, and the names of the players stay as they are. From the client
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
    var button = menu.get_node("Welcome/Panel/JoinGameButton")
    var name = menu.get_node("CreateGame/Panel/WhiteButton/Display/Label")
    var value = menu.get_node("CreateGame/Panel/Config/Clock/Value")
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
