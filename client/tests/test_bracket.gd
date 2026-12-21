extends "res://tests/TestCase.gd"

# The bracket of a knockout as the screens of the tournament build it from
# what the server sends

const Bracket = preload("res://core/Bracket.gd")

var tournament

func setup():
    var entrants = []
    for i in range(1, 9):
        entrants.append({"id": i, "name": "p%d" % i})
    # Eight players: the quarters are round 1, the semifinals round 2 and the
    # final comes after them, as the server pairs them
    tournament = {
        "format": {"system": "KNOCKOUT", "rounds": 2},
        "entrants": entrants,
        "rounds": [
            {"number": 1, "byes": [], "games": [
                {"round": 1, "table": 1, "white": 1, "black": 8, "result": "WHITE"},
                {"round": 1, "table": 2, "white": 4, "black": 5, "result": "BLACK"},
                {"round": 1, "table": 3, "white": 2, "black": 7, "result": ""},
                {"round": 1, "table": 4, "white": 3, "black": 6, "result": "DRAW"},
            ]},
        ],
    }

func test_the_seeds_meet_as_the_server_places_them():
    check_equal("eight", [1, 8, 4, 5, 2, 7, 3, 6], Bracket.seeded([1, 2, 3, 4, 5, 6, 7, 8]))
    check_equal("six, the best two rest", [1, 0, 4, 5, 2, 0, 3, 6], Bracket.seeded([1, 2, 3, 4, 5, 6]))
    check_equal("four", [1, 4, 2, 3], Bracket.seeded([1, 2, 3, 4]))

func test_the_columns_end_in_the_final():
    var columns = Bracket.build(tournament)
    check_equal("quarters, semifinals and final", [4, 2, 1], [columns[0].size(), columns[1].size(), columns[2].size()])
    check_equal("their names", ["Cuartos", "Semifinal", "Final"], [Bracket.column_name(columns[0]), Bracket.column_name(columns[1]), Bracket.column_name(columns[2])])

func test_who_goes_on():
    var columns = Bracket.build(tournament)
    check_equal("white wins", 1, columns[0][0].winner)
    check_equal("black wins", 5, columns[0][1].winner)
    check_equal("still in play", "Live", columns[0][2].state)
    check_equal("a draw goes to black", 6, columns[0][3].winner)
    var semifinal = columns[1][0]
    check_equal("the winners meet next", [1, 5], [semifinal.white, semifinal.black])
    check_equal("before it is paired", "Upcoming", semifinal.state)
    check_equal("one still to know", [Bracket.UNKNOWN, 6], [columns[1][1].white, columns[1][1].black])

func test_a_round_paired_takes_its_colours():
    tournament.rounds[0].games[2].result = "WHITE"
    tournament.rounds.append({"number": 2, "byes": [], "games": [
        {"round": 2, "table": 1, "white": 1, "black": 5, "result": ""},
        {"round": 2, "table": 2, "white": 2, "black": 6, "result": "BLACK"},
    ]})
    var columns = Bracket.build(tournament)
    check_equal("in play", "Live", columns[1][0].state)
    check_equal("over", 6, columns[1][1].winner)
    check_equal("the final waits for one", [Bracket.UNKNOWN, 6], [columns[2][0].white, columns[2][0].black])
    tournament.rounds[1].games[0].result = "WHITE"
    tournament.final = {"round": 0, "table": 1, "white": 1, "black": 6, "result": "BLACK"}
    columns = Bracket.build(tournament)
    check_equal("the champion", 6, columns[2][0].winner)
    check("who won it", Bracket.reach_of(columns, 6).champion)
    check("and who did not", !Bracket.reach_of(columns, 1).champion)
    check_equal("three wins", 3, Bracket.wins_of(columns, 6))

func test_the_best_seeds_rest_when_the_players_are_not_a_power_of_two():
    tournament.entrants.resize(6)
    tournament.rounds = [{"number": 1, "byes": [1, 2], "games": [
        {"round": 1, "table": 1, "white": 4, "black": 5, "result": ""},
        {"round": 1, "table": 2, "white": 3, "black": 6, "result": ""},
    ]}]
    var columns = Bracket.build(tournament)
    check("1 rests", columns[0][0].bye and columns[0][0].winner == 1)
    check_equal("and waits", [1, Bracket.UNKNOWN], [columns[1][0].white, columns[1][0].black])

func test_how_far_a_player_has_got():
    var columns = Bracket.build(tournament)
    var out = Bracket.reach_of(columns, 8)
    check("out in the quarters", out.column == 0 and !out.still_in)
    var on = Bracket.reach_of(columns, 1)
    check("on to the semifinals", on.column == 1 and on.still_in)
    var playing = Bracket.reach_of(columns, 2)
    check("still playing the quarters", playing.column == 0 and playing.still_in)
    check_equal("one win", 1, Bracket.wins_of(columns, 1))
    check("nobody else", Bracket.reach_of(columns, 99) == null)
