extends Control

# The final once the tournament is over, under its row in the pairings: the
# two players at the same height, the score between them, and the champion
# with a golden edge and how it won. It is the block final-result of the
# screen Torneo — Organizador (eliminatoria terminada) in Penpot, and it
# shows the same in every system, whose tournaments all end in a final.

# How a final can be won, from the condition the archive keeps of its game,
# or from the result when it says it all
const WON_BY = {
    "LONDI": "por Londë", "FLAT": "por Quildëar", "TIME": "por tiempo", "RESIGN": "por rendición",
    "FORFEIT": "por incomparecencia", "DRAW": "por empate",
}


# The players of the final, the score, which side won it, 1 or 2, or 0 when
# both lost, and how, a key of WON_BY or "" while it is not known
func show_final(white, black, score, winner, how):
    var won_by = tr(WON_BY[how]) if WON_BY.has(how) else ""
    $White.show_finalist("Ninquë", white, winner == 1, won_by if winner == 1 else "")
    $Black.show_finalist("Morqua", black, winner == 2, won_by if winner == 2 else "")
    $Score.text = score
