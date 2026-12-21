extends "res://ui/Dialog.gd"

# The end of the game, as Partida — Fin de la partida in Penpot: who won and
# how, and for the players the offer of another game with the colours
# swapped, which the server keeps open a while. Back to the menu is the only
# way out, and the veil lets the mouse through: the moves can still be
# scrolled to see how the game went. UI adds it and takes "Menu" back to the
# menu

const RESULTS = {"WIN_1": "Ganan las blancas", "WIN_2": "Ganan las negras", "DRAW": "Empate", "BOTH_LOST": "Pierden los dos"}
const CONDITIONS = {"LONDI": "por Londë", "FLAT": "por Quildëar", "TIME": "por tiempo", "FORFEIT": "por incomparecencia"}
# Who gave up says it first
const RESIGNED = {"WIN_1": "Las negras se rinden: ganan las blancas", "WIN_2": "Las blancas se rinden: ganan las negras"}
# Milliseconds the server gives to accept a rematch
const REMATCH_TIME = 30000

@onready var Match = get_node("/root/Match")
@onready var Server = get_node("/root/Server")

# The state of the offer and the one its answers show, who accepted, and
# until when it is open
var rematch_state = ""
var shown = null
var accepted = []
var until = 0

func _ready():
    set_title(tr("Fin de la partida"))
    self.blocking = false
    stays = ["Rematch", "NoRematch"]
    connect("answered", Callable(self, "_on_answered"))
    Match.connect("rematch_changed", Callable(self, "_on_rematch_changed"))
    set_process(false)

func _exit_tree():
    Server.let_go(self)

# Who won and how, as one line: the end of a game of a tournament says it too
static func result_line(result, condition):
    if condition == "RESIGN" and RESIGNED.has(result):
        return TranslationServer.translate(RESIGNED[result])

    var line = TranslationServer.translate(RESULTS.get(result, result))

    if result != "DRAW":
        line += " " + TranslationServer.translate(CONDITIONS.get(condition, ""))

    return line

func show_result(result, condition):
    if Match.player == 0:
        set_question(result_line(result, condition))
        set_body(tr("¡Esperamos que hayas disfrutado de la partida!"))
    else:
        var mine = "WIN_%d" % Match.player
        set_question(tr("¡Has ganado!") if result == mine else (tr("Has empatado") if result == "DRAW" else tr("Has perdido")))
        set_result(result_line(result, condition))

    if Match.player != 0 and !Match.sandbox:
        rematch_state = "OPEN"
        until = Time.get_ticks_msec() + REMATCH_TIME
        set_process(true)
        _show_rematch()
    else:
        _show_actions()

# The time left counts down every frame
func _process(_delta):
    if rematch_state == "OPEN":
        _show_rematch()

func _on_answered(action):
    if action == "Menu":
        return

    var accept = action == "Rematch"
    Server.send_rematch(accept)

    if accept:
        accepted.append(Match.player)
    else:
        rematch_state = "DECLINED"

    _show_rematch()

func _on_rematch_changed(state, players, left):
    rematch_state = state
    accepted = players
    until = Time.get_ticks_msec() + left
    _show_rematch()

# What it says of the rematch: the time left, who is waiting for whom, and
# that there will be no new game as soon as one does not want it
func _show_rematch():
    var mine = accepted.has(Match.player)
    var theirs = accepted.has(3 - Match.player)
    var seconds = int(ceil(max(until - Time.get_ticks_msec(), 0) / 1000.0))
    var line = ""

    match rematch_state:
        "OPEN":
            if mine:
                line = tr("Esperando al otro jugador… %d s") % seconds
            elif theirs:
                line = tr("El otro jugador quiere otra partida · %d s") % seconds
            else:
                line = tr("¿Otra partida? Os cambiáis los colores · %d s") % seconds
        "DECLINED":
            line = tr("No habrá una nueva partida")
        "EXPIRED":
            line = tr("No habrá una nueva partida: se acabó el tiempo")

    set_body(line)

    if rematch_state != shown:
        _show_actions()

    var rematch = get_action("Rematch")

    if rematch:
        rematch.disabled = mine

# Back to the menu, and while the offer is open the answers to it. One no is
# enough at any time, even after a yes. Back to the menu is primary when it
# is alone
func _show_actions():
    shown = rematch_state

    if rematch_state == "OPEN":
        set_actions([["Menu", tr("Volver al menú"), GHOST], ["NoRematch", tr("Ahora no"), GHOST], ["Rematch", tr("Adelante"), PRIMARY]])
    else:
        set_actions([["Menu", tr("Volver al menú"), PRIMARY]])
