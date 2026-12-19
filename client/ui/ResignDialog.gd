extends Control

# Asks before resigning: a veil over the game, which nothing behind it can be
# touched through, and a window as the one of Penpot (Partida — Rendirse
# (confirmación)). Going on playing is what Enter and Escape do, so that a
# key pressed in a hurry does not give the game away. It tells the answer
# once, and goes

signal answered(resign)

func _ready():
    $Window/Box/Actions/Row/Resign.connect("pressed", self, "_answer", [true])
    $Window/Box/Actions/Row/Keep.connect("pressed", self, "_answer", [false])
    $Window/Box/Actions/Row/Keep.grab_focus()

# The player who would win
func show_winner(winner):
    $Window/Box/Body.text = (tr("La partida termina ahora y gana %s.") % winner) + "\n" + tr("En un torneo cuenta como derrota.")

func _unhandled_input(event):
    if event.is_action_pressed("ui_cancel"):
        get_tree().set_input_as_handled()
        _answer(false)

func _answer(resign):
    if is_queued_for_deletion():
        return

    emit_signal("answered", resign)
    queue_free()
