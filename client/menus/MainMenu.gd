extends Control

# The first screen: create a room, join one with its code, open the sandbox
# or the demo, or start a tournament.
# In a room each player picks a colour and a name, and once both sit either
# one starts the game with Comenzar. Before that the clock and the Henneth
# Annûn rule are chosen by whoever sits first: the second one sees them and
# cannot change them.
# Typing T4K there, out of any field, takes away the limit to the height of
# a nossë, almost as in Tak, and typing it again brings it back.
# Once seated, the card of the other colour turns the bot of this client on
# and off for that seat; with it on, Comenzar sits it and the game starts.
# The language is chosen in the first screen only, so a game opens in it.
# Escape goes back to the first screen from the others, leaving the seat and
# the room when there was one. Modo Torneo makes a tournament on the server
# and opens its lobby; Unirse a torneo enters one with its code and a name.
# Whoever leaves a game of a tournament comes back to it.

# The seconds for each player that the server takes, 0 for no clock
const CLOCKS = [0, 180, 300, 600, 900]
# The ones of a tournament, whose games always have a clock
const TOURNAMENT_CLOCKS = [180, 300, 420, 600, 900]
const TAK_CODE = "T4K"
const BOT_NAME = "Bot local"
# The game, the seconds its loading screen stays at least, and the canvas
# layer of that screen, over the ones of the game
const GAME_SCENE = "res://Game.tscn"
const LOADING_TIME = 2.0
const LOADING_LAYER = 100

# The language in use, and the other one (color.text.accent and
# color.text.muted in the Penpot design system)
const LANGUAGE_CHOSEN = Color(1, 0.788235, 0.490196)
const LANGUAGE_OTHER = Color(0.631373, 0.631373, 0.631373)

@onready var Server = get_node("/root/Server")
@onready var Match = get_node("/root/Match")
@onready var Settings = get_node("/root/Settings")
@onready var WhiteButton = $CreateGame/Panel/Margin/Form/Seats/Cards/WhiteButton
@onready var BlackButton = $CreateGame/Panel/Margin/Form/Seats/Cards/BlackButton
@onready var Config = $CreateGame/Panel/Margin/Form/Config

# The configuration of the room as the server has it, and the seats taken
var config = {"clock": 300, "hennethAnnun": false, "tak": false, "size": 5}
var seats = {}
# The last keys typed, to find the code of the variant T4K
var typed = ""
# The bot of this client chosen for the other seat, and whether it was sent
var local_bot = false
var bot_started = false
# The seats whose player is ready, and whether this client pressed Comenzar
var ready_seats = {}
var started = false
# The game is opening, behind the loading screen
var opening = false
# The clocks of the rounds and of the final of a new tournament
var tournament_clocks = {"Rounds": 300, "Final": 420}

func _ready():
    Server.connect("user_logged", Callable(self, "_on_user_logged"))
    Server.connect("notification_received", Callable(self, "_on_notification_received"))
    _connect_button(WhiteButton, BlackButton)
    _connect_button(BlackButton, WhiteButton)
    Config.get_node("Clock/Less").connect("pressed", Callable(self, "_change_clock").bind(-1))
    Config.get_node("Clock/More").connect("pressed", Callable(self, "_change_clock").bind(1))
    Config.get_node("HennethAnnun").connect("toggled", Callable(self, "_on_henneth_annun_toggled"))
    $CreateGame/Panel/Margin/Form/Start.connect("pressed", Callable(self, "_on_start_pressed"))
    $Welcome/Language/Spanish.connect("pressed", Callable(self, "_choose_language").bind(Settings.SPANISH))
    $Welcome/Language/English.connect("pressed", Callable(self, "_choose_language").bind(Settings.ENGLISH))
    for part in tournament_clocks:
        _tournament_clock(part).get_node("Less").connect("pressed", Callable(self, "_change_tournament_clock").bind(part, -1))
        _tournament_clock(part).get_node("More").connect("pressed", Callable(self, "_change_tournament_clock").bind(part, 1))
    _show_tournament_clocks()
    $CreateTournament/Panel/Margin/Form/CreateMargin/Create.connect("pressed", Callable(self, "_on_create_tournament_pressed"))
    $Welcome/JoinTournamentButton.connect("pressed", Callable(self, "_on_join_tournament_pressed"))
    for field in ["CodeSection/InputCode", "NameSection/InputName"]:
        _join_form().get_node(field).connect("text_changed", Callable(self, "_on_join_tournament_typed"))
    _join_form().get_node("EnterButton").connect("pressed", Callable(self, "_on_enter_tournament_pressed"))
    Server.connect("tournament_created", Callable(self, "_on_tournament_created"))
    Server.connect("tournament_failed", Callable(self, "_on_tournament_failed"))
    Server.connect("tournament_message", Callable(self, "_on_tournament_message"))
    _on_join_tournament_typed()

    # Enter in a field of one line does what its button does
    for card in [WhiteButton, BlackButton]:
        _submit_with(card.get_node("Edit/InputName"), card.get_node("Edit/PlayButton"))
    _submit_with($JoinGame/Panel/Margin/Form/CodeSection/InputCode, $JoinGame/Panel/Margin/Form/JoinGameButton2)
    for field in ["CodeSection/InputCode", "NameSection/InputName"]:
        _submit_with(_join_form().get_node(field), _join_form().get_node("EnterButton"))
    for field in ["NameSection/Input", "OrganizerSection/Input"]:
        _submit_with($CreateTournament/Panel/Margin/Form/Columns/Left.get_node(field), $CreateTournament/Panel/Margin/Form/CreateMargin/Create)

    # Tournaments are made and entered on the server, as the user
    $CreateTournament/Panel/Margin/Form/CreateMargin/Create.disabled = true
    $Welcome/JoinTournamentButton.disabled = true
    _show_language()
    _show_config()

    # A player can be called as any text of the game
    for card in [WhiteButton, BlackButton]:
        card.get_node("Display/Label").set_message_translation(false)

    # Back from a game: the user logged in long ago
    if Server.logged_in():
        _on_user_logged()

    # Back from a game of a tournament still in its lobby, which is followed
    if Server.get_tournament_code() and !Server.tournament.is_empty():
        _leave_welcome()
        $TournamentRoom.visible = true
        $TournamentRoom.reopen()

func _exit_tree():
    Server.let_go(self)

# Enter in the field presses the button, while it can be pressed
func _submit_with(field, button):
    field.text_submitted.connect(func(_text):
        if button.is_visible_in_tree() and !button.disabled:
            button.pressed.emit())

# The texts of the scene change by themselves, the one of the clock does not
func _choose_language(language):
    Settings.choose_language(language)
    _show_language()
    _show_config()

func _show_language():
    var spanish = TranslationServer.get_locale() == Settings.SPANISH
    _paint_language($Welcome/Language/Spanish, spanish)
    _paint_language($Welcome/Language/English, !spanish)

func _paint_language(button, chosen):
    for state in ["font_color", "font_hover_color", "font_pressed_color"]:
        button.add_theme_color_override(state, LANGUAGE_CHOSEN if chosen else LANGUAGE_OTHER)

func _on_user_logged():
    $Welcome/Panel/Margin/Form/NewGameButton.disabled = false
    $Welcome/Panel/Margin/Form/More/JoinGameButton.disabled = false
    $CreateTournament/Panel/Margin/Form/CreateMargin/Create.disabled = false
    $Welcome/JoinTournamentButton.disabled = false

func _on_NewGameButton_pressed():
    Server.connect("room_created", _enter_room, CONNECT_ONE_SHOT)
    Server.create_room()

func _on_JoinGameButton_pressed():
    _leave_welcome()
    $JoinGame.visible = true

func _on_JoinGameCode_pressed():
    $JoinGame.visible = false
    # Codes are uppercase: typed in lowercase they would open another, empty room
    _enter_room($JoinGame/Panel/Margin/Form/CodeSection/InputCode.text.strip_edges().to_upper())

func _on_SandboxButton_pressed():
    Match.start_sandbox()
    _open_game()

func _on_DemoButton_pressed():
    Match.start_demo()
    _open_game()

# A new tournament, as designed in Penpot. It is made on the server with
# Crear torneo, which waits for the user to be logged in
func _on_TournamentButton_pressed():
    _leave_welcome()
    $CreateTournament.visible = true

func _tournament_clock(part):
    return get_node("CreateTournament/Panel/Margin/Form/Columns/Right/%sSection/Rows/Clock" % part)

func _change_tournament_clock(part, step):
    var index = TOURNAMENT_CLOCKS.find(tournament_clocks[part])
    tournament_clocks[part] = TOURNAMENT_CLOCKS[clamp(index + step, 0, TOURNAMENT_CLOCKS.size() - 1)]
    _show_tournament_clocks()

func _show_tournament_clocks():
    for part in tournament_clocks:
        var clock = _tournament_clock(part)
        var index = TOURNAMENT_CLOCKS.find(tournament_clocks[part])
        clock.get_node("Value").text = "%d min" % (tournament_clocks[part] / 60)
        clock.get_node("Less").disabled = index <= 0
        clock.get_node("More").disabled = index >= TOURNAMENT_CLOCKS.size() - 1

# The tournament with what was chosen for it, made on the server
func _on_create_tournament_pressed():
    var form = $CreateTournament/Panel/Margin/Form
    var rules = {}
    for part in ["Rounds", "Final"]:
        rules[part.to_lower()] = form.get_node("Columns/Right/%sSection/Rows/HennethAnnun" % part).button_pressed
    var left = form.get_node("Columns/Left")
    form.get_node("CreateMargin/Create").disabled = true
    Server.create_tournament({
        "name": left.get_node("NameSection/Input").text.strip_edges(),
        "organizer": left.get_node("OrganizerSection/Input").text.strip_edges(),
        "clocks": {"rounds": tournament_clocks.Rounds, "final": tournament_clocks.Final},
        "hennethAnnun": rules,
    })

# Its lobby, with the image and the bots chosen for it
func _on_tournament_created(code):
    var form = $CreateTournament/Panel/Margin/Form
    var image = form.get_node("Columns/Left/ImageSection/ImagePicker").image
    if image:
        Server.set_tournament_image(code, image)
    $TournamentRoom.open_new(code, image, form.get_node("Columns/Right/BotsSection/Rows/BotMode").button_pressed)
    $CreateTournament.visible = false
    $TournamentRoom.visible = true

func _join_form():
    return $JoinTournament/Panel/Margin/Form

func _on_join_tournament_pressed():
    _leave_welcome()
    $JoinTournament.visible = true
    _join_form().get_node("CodeSection/InputCode").grab_focus()

# Both the code and the name are needed to enter
func _on_join_tournament_typed(_text = ""):
    var filled = true
    for field in ["CodeSection/InputCode", "NameSection/InputName"]:
        filled = filled and _join_form().get_node(field).text.strip_edges() != ""
    _join_form().get_node("EnterButton").disabled = !filled

# The lobby opens when the tournament comes: until then the code may be one
# that no tournament has
func _on_enter_tournament_pressed():
    # Codes are uppercase, as those of the rooms
    var code = _join_form().get_node("CodeSection/InputCode").text.strip_edges().to_upper()
    _join_form().get_node("EnterButton").disabled = true
    $TournamentRoom.join(code, _join_form().get_node("NameSection/InputName").text.strip_edges())

func _on_tournament_message(_message):
    if $JoinTournament.visible:
        $JoinTournament.visible = false
        $TournamentRoom.visible = true

# A code that no tournament has, or a server that does not answer: the code
# is typed again
func _on_tournament_failed():
    $CreateTournament/Panel/Margin/Form/CreateMargin/Create.disabled = !Server.logged_in()

    if $JoinTournament.visible:
        var input = _join_form().get_node("CodeSection/InputCode")
        input.text = ""
        input.placeholder_text = tr("No hay ningún torneo con ese código")
        input.grab_focus()
        _on_join_tournament_typed()

# Before the fields, which would keep Escape
func _input(event):
    if !event.is_action_pressed("ui_cancel") or $Welcome.visible or opening:
        return
    # Getting ready for a game of a tournament cannot be left
    if $TournamentRoom.has_node("ReadyDialog"):
        get_viewport().set_input_as_handled()
        return
    get_viewport().set_input_as_handled()
    _back_to_welcome()

# The first screen again, as it opens: the seat taken is left, so the room
# does not keep it, and the connection to the room is closed
func _back_to_welcome():
    set_process_input(false)
    if $CreateGame.visible and seats.has(Match.player):
        Server.send_leave_game(Match.player)
        # The message goes out before the connection closes
        await get_tree().create_timer(0.2).timeout
    if $CreateGame.visible:
        Server.leave_room()
    if $TournamentRoom.visible or $JoinTournament.visible:
        # It waits only when a player has to say it leaves
        await $TournamentRoom.leave()
    Match.player = 0
    get_tree().reload_current_scene()

func _enter_room(code):
    Match.sandbox = false
    Match.demo = false
    seats = {}
    # The seat taken here before, to play it again when the game has started
    Match.player = Server.seat_in(code)
    $CreateGame/Panel/Margin/Form/Code/CodeLabel.text = code
    _leave_welcome()
    $CreateGame.visible = true
    Server.join_room(code)

# The game takes a while to load, at least two seconds on some computers: the
# loading screen of Penpot fills that time, over the blurred tavern. It goes
# over everything, out of the menu, so it stays while the game is made and
# leaves once the game is there and two seconds have gone by, to be read
# where the load is quicker
func _open_game():
    if opening:
        return

    opening = true
    var screen = CanvasLayer.new()
    screen.name = "LoadingScreen"
    screen.layer = LOADING_LAYER
    get_tree().root.add_child(screen)

    for node in [$BackgroundBlur, $Loading]:
        node.reparent(screen)
        node.visible = true

    # The time runs while the game loads, which holds everything else
    get_tree().create_timer(LOADING_TIME).timeout.connect(screen.queue_free)

    # A frame later it is on the screen, also without a window
    await get_tree().process_frame
    await get_tree().process_frame
    get_tree().change_scene_to_file(GAME_SCENE)

func _leave_welcome():
    $Background.visible = false
    $BackgroundBlur.visible = true
    $Welcome.visible = false

func _on_notification_received(message):
    match message.type:
        "PlayerJoined":
            var params = message.params
            seats[int(params.player)] = true
            _show_player(WhiteButton if params.color == "white" else BlackButton, params.name)
            _show_config()
            _offer_local_bot()
            _follow_ready()

        "ReadyChanged":
            ready_seats[int(message.params.player)] = message.params.ready
            _follow_ready()

        # A game already started opens at once: for a player coming back or
        # for someone who comes to watch
        "StatusResponse":
            var players = message.status.get("players", {})

            seats = {}
            config = message.status.get("config", config)

            ready_seats = {}

            if players.has("1"):
                seats[1] = true
                ready_seats[1] = players["1"].get("ready", false)
                _show_player(WhiteButton, players["1"].name)
            if players.has("2"):
                seats[2] = true
                ready_seats[2] = players["2"].get("ready", false)
                _show_player(BlackButton, players["2"].name)

            _show_config()
            _show_local_bot()

            # A game of a tournament that ended because nobody started it has
            # no board, and nothing to show
            if message.status.state != "NOT_STARTED" and message.status.get("board"):
                _open_game()

        "StartGame":
            _open_game()

        "PlayerLeft":
            seats.erase(int(message.params.player))
            ready_seats.erase(int(message.params.player))
            _show_config()
            _offer_local_bot()

        "ConfigChanged":
            config = message.params.config
            _show_config()

        # A change refused: what shows goes back to what the server has
        "Error":
            _show_config()

func _connect_button(button, other):
    button.connect("pressed", Callable(self, "_on_color_pressed").bind(button, other))
    button.get_node("Edit/PlayButton").connect("pressed", Callable(self, "_on_play_pressed").bind(button))

func _disconnect_button(button):
    if button.is_connected("pressed", Callable(self, "_on_color_pressed")):
        button.disconnect("pressed", Callable(self, "_on_color_pressed"))
        button.get_node("Edit/PlayButton").disconnect("pressed", Callable(self, "_on_play_pressed"))

func _on_color_pressed(button, other):
    button.set_size(Vector2(141, 300))

    if !other.get_node("Display").visible:
        other.set_size(Vector2(141, 200))

    button.get_node("Edit").visible = true
    other.get_node("Edit").visible = false

func _on_play_pressed(button):
    _disconnect_button(WhiteButton)
    _disconnect_button(BlackButton)

    Match.player = 1 if button == WhiteButton else 2
    Server.send_join_player(Match.player, "white" if Match.player == 1 else "black", button.get_node("Edit/InputName").text)

# Seated, with the other seat free, its card turns the bot on and off; when
# someone else sits there it is gone
func _offer_local_bot():
    var free = seats.has(Match.player) and !seats.has(3 - Match.player)
    var card = _card(3 - Match.player) if Match.player != 0 else null

    if card and free and !card.is_connected("pressed", Callable(self, "_toggle_local_bot")):
        card.connect("pressed", Callable(self, "_toggle_local_bot"))
    elif card and !free and !bot_started and card.is_connected("pressed", Callable(self, "_toggle_local_bot")):
        card.disconnect("pressed", Callable(self, "_toggle_local_bot"))

    if !free and !bot_started:
        local_bot = false

    _show_local_bot()

func _card(player):
    return WhiteButton if player == 1 else BlackButton

func _toggle_local_bot():
    local_bot = !local_bot
    _show_local_bot()

# The label under the card of the bot, and the button to start under the
# options of the game: always there, and it can be pressed once both players
# are, this one seated and the other one too or the bot chosen for its seat.
# The options are not needed
func _show_local_bot():
    var label = $CreateGame/Panel/Margin/Form/Seats/Cards/LocalBot
    var start = $CreateGame/Panel/Margin/Form/Start
    var seated = Match.player != 0 and seats.has(Match.player)
    label.visible = local_bot
    start.disabled = !seated or !(seats.has(3 - Match.player) or local_bot) or started

    if local_bot:
        var card = _card(3 - Match.player)
        label.position = Vector2(card.position.x, card.position.y + card.size.y + 4)
        label.size.x = card.size.x

# Either player starts the game for both: this one says it is ready, and the
# other one follows (_follow_ready). The bot is ready as soon as it sits
func _on_start_pressed():
    started = true

    if local_bot and !seats.has(3 - Match.player):
        bot_started = true
        Server.start_bot(3 - Match.player, tr(BOT_NAME))
    else:
        Server.send_set_ready(true)

    _show_local_bot()

# The other player pressed Comenzar, or is a bot: this one gets ready too, and
# the server starts the game
func _follow_ready():
    var seated = Match.player != 0 and seats.has(Match.player)

    if seated and ready_seats.get(3 - Match.player, false) and !ready_seats.get(Match.player, false):
        ready_seats[Match.player] = true
        started = true
        Server.send_set_ready(true)
        _show_local_bot()

# The seat is taken: it shows the name and cannot be picked any more
func _show_player(button, name):
    _disconnect_button(button)
    button.set_size(Vector2(141, 250))
    button.get_node("Display").visible = true
    button.get_node("Display/Label").text = name
    button.get_node("Edit").visible = false

# The configuration can change while nobody sits, or by the one sitting alone
func can_change_config():
    if seats.size() == 0:
        return true

    return seats.size() == 1 and seats.has(Match.player)

func _show_config():
    var clock = int(config.get("clock", 300))
    var index = CLOCKS.find(clock)
    var editable = can_change_config()
    var rule = Config.get_node("HennethAnnun")

    Config.get_node("Clock/Value").text = tr("Sin reloj") if clock == 0 else "%d min" % (clock / 60)
    Config.get_node("Clock/Less").disabled = !editable or index <= 0
    Config.get_node("Clock/More").disabled = !editable or index < 0 or index >= CLOCKS.size() - 1
    rule.set_pressed_no_signal(config.get("hennethAnnun", false))
    rule.disabled = !editable
    # A rule of the Rangers of Ithilien, who only played on 5×5
    rule.visible = int(config.get("size", 5)) == 5
    Config.get_node("Tak").visible = config.get("tak", false)

# Only keys that no field took arrive here
func _unhandled_input(event):
    if !(event is InputEventKey) or !event.pressed or event.echo or event.unicode == 0 or !$CreateGame.visible:
        return

    typed = (typed + char(event.unicode).to_upper()).right(TAK_CODE.length())

    if typed == TAK_CODE and can_change_config():
        typed = ""
        Server.send_change_config({"tak": !config.get("tak", false)})

func _change_clock(step):
    var index = CLOCKS.find(int(config.get("clock", 300)))
    Server.send_change_config({"clock": CLOCKS[clamp(index + step, 0, CLOCKS.size() - 1)]})

func _on_henneth_annun_toggled(on):
    Server.send_change_config({"hennethAnnun": on})
