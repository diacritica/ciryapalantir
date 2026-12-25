extends Control

# The panels over the table: whose turn it is and the clocks, the moves
# played, the room code, a line of help and the buttons to confirm or undo a
# turn. Some parts have scripts of their own:
#
#   ui/MoveEntry.gd       the field to write a move, a node of the scene
#   ui/Dialog.gd          every question the game asks: to leave, to resign…
#   ui/GameOverDialog.gd  the end of the game and the offer of a rematch
#   ui/ResignButton.gd    the button to resign
#   ui/DemoPanel.gd       the panels in the demo and the replay of a list
#   ui/TournamentGame.gd  in a game of a tournament, its end, the review and
#                         the next game

const DemoPanel = preload("res://ui/DemoPanel.gd")
const Notation = preload("res://core/Notation.gd")
const Dialog = preload("res://ui/Dialog.gd")
const DialogScene = preload("res://ui/Dialog.tscn")
const GameOverDialog = preload("res://ui/GameOverDialog.tscn")
const TournamentGame = preload("res://ui/TournamentGame.gd")
const TournamentGames = preload("res://core/TournamentGames.gd")

signal turn_confirmation(confirmed)
# Settings.STORY or Settings.HIGH_CONTRAST, chosen by its buttons, and the
# board seen from above or not, by its switch
signal view_chosen(view)
signal schematic_chosen(on)

# Seconds a passing message stays before the help comes back
const MESSAGE_TIME = 4.0
# Space between the help and the turn buttons under it
const HELP_GAP = 8

# The amber of the text, lighter than the amber of the edges and the icons
# (color.text.accent in the Penpot design system)
const TEXT_ACCENT = Color(1, 0.788235, 0.490196)
# The clock that runs, the one that waits, and one with little time left
const CLOCK_RUNNING = Color(1, 0.788235, 0.490196)
const CLOCK_WAITING = Color(0.631373, 0.631373, 0.631373)
const CLOCK_SHORT = Color(0.95, 0.33, 0.27)
# Milliseconds under which the clock turns red, and shows tenths
const SHORT_TIME = 30000
const TENTHS_TIME = 10000

# The button of the view in use, and the other one
const VIEW_CHOSEN = Color(1, 0.690196, 0.258824)
const VIEW_OTHER = Color(0.631373, 0.631373, 0.631373, 0.7)
# In the high contrast view the help is white on black with a thin amber edge,
# as the button to confirm, and without the dark outline that the story
# needs over the wood
const HIGH_CONTRAST_HELP_BACKGROUND = Color(0.04, 0.04, 0.04, 0.92)
const HIGH_CONTRAST_HELP_TEXT = Color(1, 1, 1)
const HIGH_CONTRAST_HELP_EDGE = Color(1, 0.690196, 0.258824)
const HIGH_CONTRAST_HELP_EDGE_WIDTH = 1
const HIGH_CONTRAST_HELP_OUTLINE = Color(0, 0, 0, 0)

# Room under the seals of the rules in the panel of the code
const SEAL_MARGIN = 10

@onready var Match = get_node("/root/Match")
@onready var Server = get_node("/root/Server")
@onready var Settings = get_node("/root/Settings")
# The frames of the player whose turn it is and of the other one, and the
# ones of their clocks
@onready var inactive_style = load("res://assets/interface/player_waiting.tres")
@onready var active_style = load("res://assets/interface/player_active.tres")
@onready var clock_waiting_style = load("res://assets/interface/clock_waiting.tres")
@onready var clock_running_style = load("res://assets/interface/clock_running.tres")

# Counts the passing messages, so an old one does not hide a newer one
var messages = 0
# The message says a nossë is too high for now
var telling_too_tall = false
# The look of the help in the story, and in the high contrast view
var story_help = {}
var high_contrast_help = {}
# The bottom of the panel of the code before the seals of the rules, and the
# top of the first seal
var code_bottom = 0
var seal_top = 0
# The room that a name of a tournament in two lines takes in the panel
var name_extra = 0

func _ready():
    mouse_filter = MOUSE_FILTER_IGNORE
    $CodePanel.visible = !Match.sandbox
    Server.connect("connection_success", Callable(self, "_show_room"))
    Server.connect("notification_received", Callable(self, "_on_notification"))
    Server.connect("connection_lost", Callable(self, "_on_connection_lost"))
    Server.connect("connection_success", Callable(self, "_show_help"))
    Match.connect("phase_changed", Callable(self, "_on_phase_changed"))
    Match.connect("turn_played", Callable(self, "_on_turn_played"))
    Match.connect("history", Callable(self, "_on_history"))
    Match.connect("move_changed", Callable(self, "_on_move_changed"))
    Match.connect("turn_refused", Callable(self, "_on_turn_refused"))
    Match.connect("game_over", Callable(self, "_on_game_over"))
    Match.connect("status_received", Callable(self, "_show_rules"))
    $TurnPanel/Confirm.connect("pressed", Callable(self, "_on_confirm_pressed"))
    $TurnPanel/Undo.connect("pressed", Callable(self, "_on_undo_pressed"))
    $Resign.connect("pressed", Callable(self, "_ask_to_resign"))
    # Invisible for now, in the bottom left corner
    $Exit.connect("pressed", Callable(self, "_ask_to_leave"))
    # A player can be called as any text of the game
    $WhiteTurn/User.set_message_translation(false)
    $BlackTurn/User.set_message_translation(false)
    $MoveEntry.connect("confirm_requested", Callable(self, "_on_confirm_requested"))
    $View/Story.connect("pressed", Callable(self, "_choose_view").bind(Settings.STORY))
    $View/HighContrast.connect("pressed", Callable(self, "_choose_view").bind(Settings.HIGH_CONTRAST))
    $View/Schematic.set_pressed_no_signal(Settings.schematic)
    $View/Schematic.toggled.connect(func(on): schematic_chosen.emit(on))
    show_view()

    _show_room()
    _show_rules()
    _on_phase_changed(Match.phase)

    # Opened in a game already started: the status came while in the menu
    if Match.status:
        _on_history(Match.status.get("moves", []))

    if Match.demo:
        var demo = DemoPanel.new()
        demo.name = "Demo"
        add_child(demo)

    if is_tournament_game():
        var tournament = TournamentGame.new()
        tournament.name = "Tournament"
        add_child(tournament)

func _exit_tree():
    Server.let_go(self)

# A game of the tournament followed, played or watched by this client
func is_tournament_game():
    var online = !Match.sandbox and !Match.demo
    return online and Server.get_tournament_code() != "" and TournamentGames.game_in(Server.tournament, Server.get_code()) != null

# The clocks count down every frame between the messages of the server
func _process(_delta):
    var shown = Match.has_clock() and !Match.sandbox and !Match.demo

    for seat in [1, 2]:
        var clock = (_turn_panel(seat)).get_node("Clock")
        clock.visible = shown

        if shown:
            _show_clock(clock, seat)

func _turn_panel(seat):
    return $WhiteTurn if seat == 1 else $BlackTurn

func _show_clock(clock, seat):
    var left = Match.time_left(seat)
    var running = Match.clock_running == seat
    var label = clock.get_node("Time")

    label.text = clock_text(left)
    clock.set("theme_override_styles/panel", clock_running_style if running else clock_waiting_style)

    if left < SHORT_TIME:
        label.set("theme_override_colors/font_color", CLOCK_SHORT)
    else:
        label.set("theme_override_colors/font_color", CLOCK_RUNNING if running else CLOCK_WAITING)

# 4:59 with whole seconds, and 9.4 with tenths at the end
static func clock_text(milliseconds):
    if milliseconds < TENTHS_TIME:
        return "%d.%d" % [milliseconds / 1000, (milliseconds % 1000) / 100]

    var seconds = milliseconds / 1000
    return "%d:%02d" % [seconds / 60, seconds % 60]

func _show_room():
    if is_tournament_game():
        _show_tournament()
    else:
        $CodePanel/CodeText/Code.text = Server.get_code()
    $WhiteTurn/User.text = Server.get_player_name("white")
    $BlackTurn/User.text = Server.get_player_name("black")

# In a game of a tournament the panel names the tournament and gives its code,
# in place of the link and the code of the game, as in Torneo — Tu turno in
# Penpot: with that code a player who loses the connection comes back to the
# tournament, and to this game if it is still played. A long name takes two
# lines, and what is under it goes down
func _show_tournament():
    var share = $CodePanel/ShareText
    var code = $CodePanel/CodeText
    var name_label = share.get_node("Link")

    if code_bottom == 0:
        code_bottom = $CodePanel.offset_bottom
        seal_top = $CodePanel/HennethAnnun.offset_top

    share.get_node("Label").text = tr("Torneo")
    code.get_node("Label").text = tr("Código del torneo")
    code.get_node("Code").text = Server.get_tournament_code()
    # The name is the organizer's, not a text of the game
    name_label.set_message_translation(false)
    name_label.clip_text = false
    name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    name_label.max_lines_visible = 2
    var name = Server.tournament.get("config", {}).get("name", "")
    name_label.text = name if name else tr("Torneo sin nombre")

    var lines = min(name_label.get_line_count(), 2)
    var extra = (lines - 1) * (name_label.get_line_height() + name_label.get_theme_constant("line_spacing"))
    var shift = extra - name_extra
    name_extra = extra
    name_label.offset_bottom += shift
    code.offset_top += shift
    code.offset_bottom += shift
    _show_rules()

func _choose_view(view):
    emit_signal("view_chosen", view)
    show_view()

func show_view():
    $View/Story.modulate = VIEW_OTHER if Settings.high_contrast() else VIEW_CHOSEN
    $View/HighContrast.modulate = VIEW_CHOSEN if Settings.high_contrast() else VIEW_OTHER

    if story_help.is_empty():
        _make_help_looks()

    var look = high_contrast_help if Settings.high_contrast() else story_help
    var label = $HelpPanel/AdviceLavel
    $HelpPanel.add_theme_stylebox_override("panel", look.panel)
    label.add_theme_color_override("font_color", look.color)
    label.add_theme_color_override("font_outline_color", look.outline_color)
    label.add_theme_constant_override("outline_size", look.outline_size)

func _make_help_looks():
    var label = $HelpPanel/AdviceLavel
    # In Godot 4 the outline is of the label, not of its font
    story_help = {
        "panel": label.get_parent().get_theme_stylebox("panel"),
        "color": label.get_theme_color("font_color"),
        "outline_color": label.get_theme_color("font_outline_color"),
        "outline_size": label.get_theme_constant("outline_size"),
    }

    var panel = StyleBoxFlat.new()
    panel.bg_color = HIGH_CONTRAST_HELP_BACKGROUND
    panel.border_color = HIGH_CONTRAST_HELP_EDGE
    panel.set_border_width_all(HIGH_CONTRAST_HELP_EDGE_WIDTH)
    var outline = story_help.outline_size if HIGH_CONTRAST_HELP_OUTLINE.a > 0 else 0
    high_contrast_help = {"panel": panel, "color": HIGH_CONTRAST_HELP_TEXT, "outline_color": HIGH_CONTRAST_HELP_OUTLINE, "outline_size": outline}

# The seals of the Henneth Annûn rule and the variant T4K, one under the
# other below the code, when the game has them; the panel grows for them
func _show_rules(_status = null, _catching_up = false):
    if code_bottom == 0:
        code_bottom = $CodePanel.offset_bottom
        seal_top = $CodePanel/HennethAnnun.offset_top

    $CodePanel/HennethAnnun.visible = Match.henneth_annun()
    $CodePanel/Tak.visible = Match.tak()
    var top = seal_top + name_extra
    var seal_height = $CodePanel/HennethAnnun.size.y

    for seal in [$CodePanel/HennethAnnun, $CodePanel/Tak]:
        if seal.visible:
            seal.offset_top = top
            seal.offset_bottom = top + seal_height
            top += seal_height

    if !Match.demo:
        $CodePanel.offset_bottom = max(code_bottom + name_extra, $CodePanel.offset_top + top + SEAL_MARGIN)

func _on_phase_changed(phase):
    $TurnPanel.visible = phase == Match.Phase.MY_TURN and !Match.demo
    $MoveEntry.show_for_turn(phase == Match.Phase.MY_TURN and !Match.demo and Match.player != 0)
    $Resign.visible = Match.can_resign()

    if !$Resign.visible and has_node("ResignDialog"):
        $ResignDialog.queue_free()
        $Resign.open = false

    # No turns in the demo
    if Match.demo:
        return

    _enable_confirm()

    var active = $WhiteTurn if Match.current == 1 else $BlackTurn
    var inactive = $BlackTurn if Match.current == 1 else $WhiteTurn

    active.set("theme_override_styles/panel", active_style)
    active.get_node("CurrentTurn").visible = true
    inactive.set("theme_override_styles/panel", inactive_style)
    inactive.get_node("CurrentTurn").visible = false

    _show_help()

# The help for the phase of the game
func _show_help():
    var text = ""

    # DemoPanel says what there is to say
    if Match.demo:
        return

    match Match.phase:
        Match.Phase.WAITING:
            text = tr("Esperando a que empiece la partida")
        Match.Phase.MY_TURN:
            if Match.opening():
                text = tr("Toma una cirya de tu oponente y ubícala en un sat")
            elif Match.hallacirya_due():
                text = tr("Henneth Annûn: es tu turno de poner la Hallacirya")
        Match.Phase.SUBMITTED:
            text = tr("Esperando al servidor…")
        Match.Phase.OPPONENT:
            text = tr("Turno de las blancas") if Match.current == 1 else tr("Turno de las negras")

    help(text)

# The help sits where the turn buttons are, or just above them when they show
func help(text):
    var panel = $HelpPanel
    var height = panel.size.y
    var bottom = $TurnPanel.offset_top - HELP_GAP if $TurnPanel.visible else $TurnPanel.offset_top + ($TurnPanel.size.y + height) / 2

    panel.offset_bottom = bottom
    panel.offset_top = bottom - height
    panel.get_node("AdviceLavel").text = text
    panel.visible = text != ""

# A message for a few seconds, then the help again. A signal and not a
# yield, so leaving the game meanwhile does not resume it on a freed scene
func say(text):
    messages += 1
    help(text)
    get_tree().create_timer(MESSAGE_TIME).connect("timeout", Callable(self, "_after_message").bind(messages))

func _after_message(mine):
    if mine == messages:
        _show_help()

# It stays until the connection is back
func _on_connection_lost():
    messages += 1
    help(tr("Reconectando…"))

# A break that leaves a nossë too high for now says how to go on, and the
# help comes back as soon as it is not
func _on_move_changed(_notation):
    var tall = _enable_confirm()

    if tall != null:
        var name = Notation.square_name(tall)

        # A full nossë takes nothing, as a tampa: going on does not help
        if Match.move.before.stack(tall).size() >= Match.board.size():
            say(tr("En %s había un nossë lleno: no se le puede soltar nada encima") % name)
        else:
            say(tr("En %s hay %d piezas: sigue rompiendo el nossë hasta dejar %d como mucho") % [name, Match.board.stack(tall).size(), Match.board.size()])

        telling_too_tall = true
    elif telling_too_tall:
        telling_too_tall = false
        messages += 1
        _show_help()

# Confirming needs a move, and no nossë left too high on the way. The square
# of the one too high, if any
func _enable_confirm():
    var tall = Match.too_tall()
    $TurnPanel/Confirm.disabled = Match.move_notation() == "" or tall != null
    return tall

func _on_turn_refused(reason):
    say(tr("Movimiento no válido: %s") % reason)

func _on_notification(message):
    match message.type:
        "UserJoined":
            say(tr("Alguien ha entrado en la sala"))
        "UserLeft":
            say(tr("Alguien ha salido de la sala"))
        "PlayerJoined":
            _show_room()

func _on_game_over(result, condition):
    if has_node("Tournament"):
        $Tournament.game_over(result, condition)
        return

    var dialog = GameOverDialog.instantiate()
    dialog.name = "GameOver"
    dialog.connect("answered", Callable(self, "_on_game_over_answered"))
    add_child(dialog)
    dialog.show_result(result, condition)

func _on_game_over_answered(action):
    if action == "Menu":
        _back_to_menu()

# Escape asks too, Enter confirms the turn like its button, and a click on
# the table leaves the moves, so their selection does not keep the keys
func _unhandled_input(event):
    if event.is_action_pressed("ui_cancel"):
        _ask_to_leave()
    elif event is InputEventKey and event.pressed and !event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
        if $TurnPanel.visible and !$TurnPanel/Confirm.disabled and !blocks_table():
            get_viewport().set_input_as_handled()
            _on_confirm_pressed()
    elif event is InputEventMouseButton and event.pressed:
        $Moves/MovesText.release_focus()

# A dialog asks something, and the table waits for the answer
func blocks_table():
    return has_node("Leave") or has_node("Renounce") or has_node("ResignDialog") or has_node("TournamentOver") or has_node("ReadyDialog")

func _ask_to_resign():
    if has_node("ResignDialog") or !Match.can_resign():
        return

    # Going on playing is what Enter and Escape do, so that a key pressed in
    # a hurry does not give the game away
    var dialog = DialogScene.instantiate()
    dialog.name = "ResignDialog"
    dialog.set_title(tr("Rendirse"))
    dialog.set_question(tr("¿Quieres rendirte?"))
    var winner = Server.get_player_name("black" if Match.player == 1 else "white")
    dialog.set_body((tr("La partida termina ahora y gana %s.") % winner) + "\n" + tr("En un torneo cuenta como derrota."))
    dialog.set_actions([["Resign", tr("Rendirse"), Dialog.DANGER], ["Keep", tr("Seguir jugando"), Dialog.PRIMARY]])
    dialog.cancel = "Keep"
    dialog.connect("answered", Callable(self, "_on_resign_answered"))
    add_child(dialog)
    # Lit over the veil, so it shows where the question comes from
    move_child($Resign, get_child_count() - 1)
    $Resign.open = true

func _on_resign_answered(action):
    $Resign.open = false

    if action == "Resign":
        Match.resign()

func _ask_to_leave():
    if has_node("Leave") or has_node("ResignDialog") or has_node("TournamentOver") or has_node("ReadyDialog"):
        return

    var question = tr("¿Volver al menú de inicio?")
    var body = ""

    if Match.sandbox:
        body = tr("La partida de sandbox se pierde.")
    elif Match.demo:
        body = tr("La posición de la demo se pierde.")
    elif has_node("Tournament") and (Match.phase == Match.Phase.FINISHED or Match.player == 0):
        question = tr("¿Volver al torneo?")
    elif Match.player != 0 and Match.phase != Match.Phase.FINISHED:
        body = tr("Tu asiento te espera: entra con el código %s para seguir.") % Server.get_code()

    var dialog = DialogScene.instantiate()
    dialog.name = "Leave"
    dialog.set_title(tr("Salir de la partida"))
    dialog.set_question(question)
    dialog.set_body(body)
    dialog.set_actions([["Leave", tr("Salir"), Dialog.GHOST], ["Keep", tr("Seguir jugando"), Dialog.PRIMARY]])
    dialog.cancel = "Keep"
    dialog.connect("answered", Callable(self, "_on_leave_answered"))
    add_child(dialog)

func _on_leave_answered(action):
    if action == "Leave":
        _back_to_menu()

# The menu, or the tournament followed: its lobby, or its screens once it
# started
func _back_to_menu():
    Match.leave()
    Settings.view = Settings.STORY
    Settings.schematic = false
    Server.leave_room()
    var started = Server.get_tournament_code() != "" and Server.tournament.get("state", "LOBBY") != "LOBBY"
    get_tree().change_scene_to_file("res://tournament/Tournament.tscn" if started else "res://menus/MainMenu.tscn")

# Enter on the empty field of the written move, as the button
func _on_confirm_requested():
    if $TurnPanel.visible and !$TurnPanel/Confirm.disabled:
        _on_confirm_pressed()

# Game answers with why the move could not be made, or "" when it is on the board
func move_written_result(error):
    if error != "":
        say(error)
        $MoveEntry.shake()
        return

    $MoveEntry.clear()
    say(tr("%s en el tablero: ENTER o Confirmar para enviarla") % Match.move_notation())

# With Henneth Annûn, another move in the turn of the hallacirya gives it up
# for ever, so it is asked first
func _on_confirm_pressed():
    if Match.renounces_hallacirya():
        _ask_to_renounce()
    else:
        emit_signal("turn_confirmation", true)

func _ask_to_renounce():
    if has_node("Renounce"):
        return

    var dialog = DialogScene.instantiate()
    dialog.name = "Renounce"
    dialog.set_title("Henneth Annûn")
    dialog.set_question(tr("¿Renuncias para siempre a tu Hallacirya?"))
    dialog.set_body(tr("Solo puede ponerse en juego en este turno."))
    dialog.set_actions([["Renounce", tr("Renuncio"), Dialog.DANGER], ["Back", tr("Volver al tablero"), Dialog.PRIMARY]])
    dialog.cancel = "Back"
    dialog.connect("answered", Callable(self, "_on_renounce_answered"))
    add_child(dialog)

func _on_renounce_answered(action):
    if action == "Renounce":
        emit_signal("turn_confirmation", true)

func _on_undo_pressed():
    emit_signal("turn_confirmation", false)

# A new move shows at the bottom of the list, which the wheel can scroll
# back; the mouse selects the moves and Ctrl+A and Ctrl+C copy them
func _on_turn_played(turn, notation):
    var moves = $Moves/MovesText

    if moves.text != "":
        moves.text += "\n"

    moves.text += "%d. %s" % [turn, notation]
    call_deferred("_show_last_move")

# Deferred, once the list has grown
func _show_last_move():
    await get_tree().process_frame
    $Moves/MovesText.scroll_vertical = $Moves/MovesText.get_line_count()

func _on_history(moves):
    $Moves/MovesText.text = ""

    for i in range(moves.size()):
        _on_turn_played(i + 1, moves[i])
