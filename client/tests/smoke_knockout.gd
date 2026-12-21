extends SceneTree

# Opens the screens of a knockout under way, as the server would send it, and
# goes through them: the pairings of the semifinals without points, the
# bracket where the standings are, and what a player still in sees. Then the
# knockout over, with the final under its row, and a knockout of sixteen,
# whose bracket is wider than its panel and scrolls.
# From the client folder:
#
#   godot --no-window --path . -s tests/smoke_knockout.gd

const NAMES = ["faro", "bruma", "coral", "alcor", "nauta", "ancla", "duna", "garza",
        "lucero", "sauce", "vela", "musgo", "orilla", "polaris", "brisa", "cierzo"]

var screen
var failures = 0

func _initialize():
    TranslationServer.set_locale("es")
    var server = root.get_node("Server")
    server.context["tournament_id"] = "KNOCKO"
    server.tournament = _eight()
    change_scene("res://tournament/Tournament.tscn")
    call_deferred("_play")

func check(label, condition):
    if !condition:
        failures += 1
        print("FAIL ", label)

# Eight players in their seed order: the quarters are over, as the server
# pairs them (1 against 8, 4 against 5, 2 against 7 and 3 against 6), and the
# semifinals are being played. The player is alcor, the fourth seed
func _eight():
    return {
        "type": "TournamentStatus", "state": "ROUNDS", "me": 4,
        "config": {"name": "Torneo de Invierno", "clocks": {"rounds": 300, "final": 420}},
        "format": {"system": "KNOCKOUT", "rounds": 2},
        "entrants": _entrants(8),
        "rounds": [
            {"number": 1, "byes": [], "games": [
                {"round": 1, "table": 1, "white": 1, "black": 8, "result": "WHITE", "room": "ROOM01"},
                {"round": 1, "table": 2, "white": 4, "black": 5, "result": "WHITE", "room": "ROOM02"},
                {"round": 1, "table": 3, "white": 2, "black": 7, "result": "WHITE", "room": "ROOM03"},
                {"round": 1, "table": 4, "white": 3, "black": 6, "result": "BLACK", "room": "ROOM04"},
            ]},
            {"number": 2, "byes": [], "games": [
                {"round": 2, "table": 1, "white": 1, "black": 4, "result": ""},
                {"round": 2, "table": 2, "white": 2, "black": 6, "result": ""},
            ]},
        ],
        "standings": [],
    }

func _entrants(count):
    var entrants = []
    for i in count:
        entrants.append({"id": i + 1, "name": NAMES[i]})
    return entrants

func _play():
    yield(self, "idle_frame")
    yield(self, "idle_frame")
    screen = current_scene
    _organizer()
    yield(_player(), "completed")
    yield(_over(), "completed")
    yield(_sixteen(), "completed")

    print("smoke: %d failures" % failures)
    quit(1 if failures else 0)

func _cards(view):
    var cards = []
    for child in view.get_children():
        if child.has_method("show_match"):
            cards.append(child)
    return cards

func _organizer():
    var box = screen.organizer
    var rows = box.get_node("Rows").get_children()
    check("the two semifinals", rows.size() == 2 and rows[0].get_node("Cells/White/Name").text == "faro" and rows[0].get_node("Cells/Black/Name").text == "alcor")
    check("without points", rows[0].get_node("Cells/White/Points").text == "")
    check("the final waits for them", box.get_node("Footer/Note").text == "La final empieza cuando acaben las 2 partidas que faltan.")
    check("the facts", screen.get_node("Facts").text == "8 jugadores · eliminatoria a 2 rondas · rondas de 5 min · final de 7 min")

    var standings = screen.standings
    check("the bracket where the standings are", standings.get_node("Bracket").visible and !standings.get_node("Scroll").visible and !standings.get_node("Captions").visible)
    check("its title", standings.get_node("Header/Title").text == "Cuadro" and standings.get_node("Header/After").text == "de cuartos a la final")
    check("and the rule of a draw", standings.get_node("Footer/Note").text == "Pasa quien gana; si empatan, pasa Morqua.")
    var cards = _cards(standings.get_node("Bracket/View"))
    check("seven matches", cards.size() == 7)
    check("faro beat garza", cards[0].state == "Done" and cards[0].get_node("White/Name").text == "faro" and cards[0].get_node("White/Mark").visible and !cards[0].get_node("Black/Mark").visible)
    check("ancla went on with Morqua", cards[3].get_node("Black/Mark").visible and cards[3].get_node("Black/Name").text == "ancla")
    check("the semifinals are in play", cards[4].state == "Live" and cards[4].get_node("White/Live").visible and cards[5].state == "Live")
    check("the final waits for both", cards[6].state == "Upcoming" and cards[6].get_node("White/Name").text == "por decidir")
    check("a match over opens its game", cards[0].playable and cards[0].mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND)
    check("the semifinal under the quarters it comes from", cards[4].rect_position.y > cards[0].rect_position.y and cards[4].rect_position.y < cards[1].rect_position.y)
    check("the final in the last column", cards[6].rect_position.x > cards[4].rect_position.x)

func _player():
    screen.get_node("Views/Player").emit_signal("pressed")
    yield(self, "idle_frame")
    var mine = screen.mine
    check("one game won", mine.get_node("Figures/Points/Value").text == "1" and mine.get_node("Figures/Points/Caption").text == "partida ganada")
    check("still in, in the semifinals", mine.get_node("Figures/Rank/Value").text == "Semifinal" and mine.get_node("Figures/Rank/Caption").text == "sigues en el torneo")
    check("the final would come next", mine.get_node("Later/Label").text == "Si ganas, la final aparecerá aquí.")
    var tab = screen.pairings.get_node("Header/TabsMargin/Tabs/Standings")
    check("the second tab is the bracket", tab.text == "Cuadro")
    tab.emit_signal("pressed")
    yield(self, "idle_frame")
    check("which takes the place of the pairings", screen.pairings.get_node("Bracket").visible and !screen.pairings.get_node("Pairings").visible and !screen.pairings.get_node("Standings").visible)
    check("with the rule under it", screen.pairings.get_node("Footer/Note").text == "Pasa quien gana; si empatan, pasa Morqua.")
    var cards = _cards(screen.pairings.get_node("Bracket/View"))
    check("wide matches", cards.size() == 7 and cards[0].rect_size.x == 280)
    screen.pairings.get_node("Header/TabsMargin/Tabs/Pairings").emit_signal("pressed")
    yield(self, "idle_frame")
    check("back to the pairings", screen.pairings.get_node("Pairings").visible and !screen.pairings.get_node("Bracket").visible)

# The semifinals over and the final drawn: Morqua takes it, and the
# tournament ends. The final shows under its row, the champion with its
# golden edge and how it won
func _over():
    var data = _eight()
    data.rounds[1].games[0].result = "BLACK"
    data.rounds[1].games[1].result = "WHITE"
    data.final = {"round": 0, "table": 1, "white": 2, "black": 4, "result": "DRAW", "room": "FINAL1"}
    data.state = "FINISHED"
    data.champion = 4
    screen.Server.tournament = data
    screen._on_tournament_message(data)
    screen._show_view(true)
    yield(self, "idle_frame")
    var final = screen.organizer.get_node("Final")
    check("the final under its row", final.visible and screen.organizer.get_node("Rows").get_child_count() == 1)
    check("bruma and alcor at the same height", final.get_node("White/Name").text == "bruma" and final.get_node("Black/Name").text == "alcor" and final.get_node("White").rect_position.y == final.get_node("Black").rect_position.y)
    check("the score between them", final.get_node("Score").text == "½–½")
    check("alcor won it on the draw", final.get_node("Black/Condition").visible and final.get_node("Black/Condition").text == "por empate" and !final.get_node("White/Condition").visible)
    check("with the golden edge", final.get_node("Black").get_stylebox("panel").border_width_top == 2 and final.get_node("White").get_stylebox("panel").border_width_top == 1)
    check("the summary of one game", screen.organizer.get_node("Header/Summary").text == "1 terminada")
    check("and the player sees it too", screen.pairings.get_node("Pairings/Final").visible)

    # A final won on the board: how comes from the archive of its game
    data.final.result = "WHITE"
    data.champion = 2
    screen._on_tournament_message(data)
    screen._on_final_archived(200, JSON.print({"code": "FINAL1", "winCondition": "LONDI"}))
    yield(self, "idle_frame")
    final = screen.organizer.get_node("Final")
    check("bruma won it by Londë", final.get_node("White/Condition").visible and final.get_node("White/Condition").text == "por Londë" and !final.get_node("Black/Condition").visible)

    screen.organizer.get_node("Header/Rounds").get_child(0).emit_signal("pressed")
    yield(self, "idle_frame")
    check("not under another round", !final.visible)
    screen._show_view(false)

# Sixteen players, the first round in play: alcor lost to nauta
func _sixteen():
    var data = _eight()
    data.entrants = _entrants(16)
    data.format.rounds = 3
    data.rounds = [{"number": 1, "byes": [], "games": [
        {"round": 1, "table": 1, "white": 1, "black": 16, "result": ""},
        {"round": 1, "table": 2, "white": 8, "black": 9, "result": "WHITE"},
        {"round": 1, "table": 3, "white": 4, "black": 13, "result": "BLACK"},
        {"round": 1, "table": 4, "white": 5, "black": 12, "result": ""},
    ]}]
    screen.Server.tournament = data
    screen._on_tournament_message(data)
    yield(self, "idle_frame")
    var standings = screen.standings
    var view = standings.get_node("Bracket/View")
    check("fifteen matches", _cards(view).size() == 15)
    check("from the round of 16", standings.get_node("Header/After").text == "de octavos a la final")
    check("wider than its panel", view.rect_min_size.x > standings.get_node("Bracket").rect_size.x)
    check("so it says to scroll", standings.get_node("Footer/Note").text == "Desliza el cuadro para ver hasta la final.")
    var mine = screen.mine
    check("alcor is out", mine.get_node("Figures/Rank/Value").text == "Fuera" and mine.get_node("Figures/Rank/Caption").text == "en octavos")
    check("and plays no more", mine.get_node("Now/Box/Game").text == "Has quedado fuera del torneo" and mine.get_node("Later/Label").text == "")
