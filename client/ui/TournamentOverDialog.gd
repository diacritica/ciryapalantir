extends Control

# The end of a game of a tournament, as in Penpot (Torneo — Fin de la
# partida): instead of the end of any other game, with no rematch and no way
# to the menu. A veil over the board, the round and the table, how the game
# went for this player, the result against whom, and what comes: how many
# games of the round are left, and that the next game opens wherever the
# player is. It goes nowhere by itself: the player reviews the game or goes
# back to the tournament, see TournamentGame.

signal review_requested
signal back_requested

func _ready():
    $Window/Box/Actions/Row/Review.connect("pressed", Callable(self, "emit_signal").bind("review_requested"))
    $Window/Box/Actions/Row/Back.connect("pressed", Callable(self, "emit_signal").bind("back_requested"))
    $Window/Box/Actions/Row/Back.grab_focus()
    # A player can be called as any text of the game
    $Window/Box/Result.set_message_translation(false)

# The ribbon, the outcome for this player, who won and how, and what comes
func show_end(ribbon, outcome, result, coming):
    $Window/Box/Title/Label.text = ribbon
    $Window/Box/Question.text = outcome
    $Window/Box/Result.text = result
    $Window/Box/Body.text = coming

# Escape goes nowhere: the player chooses
func _unhandled_input(event):
    if visible and event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
