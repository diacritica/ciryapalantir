extends SceneTree

# Opens the screens of the tournament, the test of a design made in Penpot,
# and goes through them: the pairings of the round in play and of the first
# one, the standings, the view of a player and its tabs. The numbers are the
# ones of tournament.json, the third of five rounds of a Swiss tournament of
# 24. From the client folder:
#
#   godot --no-window --path . -s tests/smoke_tournament.gd

var screen
var failures = 0

func _initialize():
    TranslationServer.set_locale("es")
    change_scene("res://tournament/Tournament.tscn")
    call_deferred("_play")

func check(label, condition):
    if !condition:
        failures += 1
        print("FAIL ", label)

func _play():
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    screen = current_scene
    _numbers()
    _organizer()
    yield(_first_round(), "completed")
    yield(_player(), "completed")

    print("smoke: %d failures" % failures)
    quit(1 if failures else 0)

# The points the players bring to the third round, and the standings after
# the second one, with Buchholz breaking the ties. It is a Swiss tournament:
# a win is 2 points and a draw 1
func _numbers():
    check("halves are written as the pairings write them", screen.half(0.0) == "0" and screen.half(0.5) == "½" and screen.half(1.5) == "1½" and screen.half(2.0) == "2")
    var points = screen.points_before(3)
    check("faro and nauta come to the third round with 4", points["faro"] == 4.0 and points["nauta"] == 4.0)
    check("garza with 3", points["garza"] == 3.0)
    var order = screen.standings_after(2)
    check("24 players in the standings", order.size() == 24)
    check("faro leads with 4 and a Buchholz of 4", order[0].name == "faro" and order[0].points == 4.0 and order[0].tiebreak == 4.0)
    check("bruma, coral and nauta share the second place", order[1].rank == 2 and order[2].rank == 2 and order[3].rank == 2 and order[3].name == "nauta")
    check("alcor is fifth, after the three of them", order[4].name == "alcor" and order[4].rank == 5)
    check("penumbra is last", order[23].name == "penumbra" and order[23].rank == 24)

# The round in play: twelve games, seven of them being played
func _organizer():
    var box = screen.organizer
    var rows = box.get_node("Rows").get_children()
    check("twelve tables", rows.size() == 12)
    check("table 1 is faro against nauta, in play", rows[0].get_node("Cells/White/Name").text == "faro" and rows[0].get_node("Cells/Black/Name").text == "nauta" and rows[0].state == "Live")
    check("and its action is to watch it", rows[0].get_node("Cells/Action/Button").text == "Observar")
    check("table 10 still to start, with nothing to do", rows[9].state == "Waiting" and not rows[9].get_node("Cells/Action/Button").visible)
    check("table 7 is over, 1–0", rows[6].state == "Done" and rows[6].get_node("Cells/Result").text == "1–0")
    check("the summary of the round", box.get_node("Header/Summary").text == "7 en juego · 4 terminadas · 1 por empezar")
    check("the next round waits for the 8 games left", box.get_node("Footer/Note").text == "La ronda 4 empieza cuando acaben las 8 partidas que faltan.")
    check("the facts say the clocks of the rounds and of the final", screen.get_node("Facts").text == "24 jugadores · suizo a 5 rondas · rondas de 5 min · final de 7 min")
    var steps = []
    for child in box.get_node("Header/Rounds").get_children():
        if child.has_method("set_state"):
            steps.append(child)
    check("five rounds and the final, the third in play and on show", steps.size() == 6 and steps[2].state == "Live" and steps[2].selected and steps[0].state == "Done" and steps[4].state == "Upcoming" and steps[5].state == "Upcoming")

# A click on the first round shows its pairings, all of them over
func _first_round():
    var box = screen.organizer
    var first = box.get_node("Header/Rounds").get_child(0)
    first.emit_signal("pressed")
    yield(self, "idle_frame")
    var rows = box.get_node("Rows").get_children()
    var over = 0
    for row in rows:
        if row.state == "Done":
            over += 1
    check("the first round has its twelve games over", rows.size() == 12 and over == 12)
    check("everybody came to it with 0", rows[0].get_node("Cells/White/Points").text == "0")
    check("with its two draws", rows[6].get_node("Cells/Result").text == "½–½" and rows[7].get_node("Cells/Result").text == "½–½")
    check("the summary says it", box.get_node("Header/Summary").text == "12 terminadas")
    check("the next round still waits for the third", "ronda 4" in box.get_node("Footer/Note").text)

# The player sees their own game marked and goes back to it from there
func _player():
    screen.get_node("Views/Player").emit_signal("pressed")
    yield(self, "idle_frame")
    check("the view of the player", screen.get_node("Player").visible and not screen.get_node("Organizer").visible)
    var mine = screen.mine
    check("4 points, second of 24 and tied", mine.get_node("Figures/Points/Value").text == "4" and mine.get_node("Figures/Rank/Value").text == "2.º" and "empatado" in mine.get_node("Figures/Rank/Caption").text)
    check("now at table 1 against faro", mine.get_node("Now/Box/Game").text == "Mesa 1 · contra faro")
    check("with Morqua", mine.get_node("Now/Box/Side/Label").text == "Juegas con Morqua")
    var games = mine.get_node("Games").get_children()
    check("two games played, both won", games.size() == 2 and games[0].result == "Win" and games[1].result == "Win")
    check("the first one with Morqua, 0–1", games[0].get_node("Cells/Result/Score").text == "0–1")
    var rows = screen.pairings.get_node("Pairings/Rows").get_children()
    check("their game is marked", rows[0].emphasis == "Mine" and rows[0].get_node("Mine").visible)
    check("and its action takes them back to it", rows[0].get_node("Cells/Action/Button").text == "Volver")
    check("the other games are not marked", rows[1].emphasis == "None")

    screen.pairings.get_node("Header/TabsMargin/Tabs/Standings").emit_signal("pressed")
    yield(self, "idle_frame")
    check("the standings in place of the pairings", screen.pairings.get_node("Standings").visible and not screen.pairings.get_node("Pairings").visible)
    var list = screen.pairings.get_node("Standings/Scroll/List").get_children()
    check("with the player marked", list[3].emphasis == "Mine" and list[0].emphasis == "None")
