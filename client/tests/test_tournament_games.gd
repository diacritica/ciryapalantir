extends "res://tests/TestCase.gd"

# The games of a tournament as the lobby and the game read them

const TournamentGames = preload("res://core/TournamentGames.gd")

var tournament

func setup():
    tournament = {
        "me": 2,
        "format": {"system": "SWISS", "rounds": 2},
        "entrants": [{"id": 1, "name": "faro"}, {"id": 2, "name": "bruma"}, {"id": 3, "name": "niebla"}, {"id": 4, "name": "orilla"}],
        "rounds": [
            {"number": 1, "games": [
                {"round": 1, "table": 1, "white": 1, "black": 2, "result": "", "room": "AAAAAA"},
                {"round": 1, "table": 2, "white": 3, "black": 4, "result": "", "room": "BBBBBB"},
            ]},
        ],
    }

func test_the_game_to_play():
    check_equal("its room", "AAAAAA", TournamentGames.open_game(tournament).room)
    check_equal("as black", 2, TournamentGames.seat_in(tournament, TournamentGames.open_game(tournament)))

    tournament.rounds[0].games[0].result = "WHITE"
    check("none once it ended", TournamentGames.open_game(tournament) == null)

    tournament.me = 0
    tournament.rounds[0].games[0].result = ""
    check("none for whoever does not play", TournamentGames.open_game(tournament) == null)

func test_the_game_of_the_next_round():
    tournament.rounds[0].games[0].result = "WHITE"
    tournament.rounds.append({"number": 2, "games": [{"round": 2, "table": 1, "white": 2, "black": 3, "result": "", "room": "CCCCCC"}]})
    check_equal("the new one", "CCCCCC", TournamentGames.open_game(tournament).room)
    check_equal("as white", 1, TournamentGames.seat_in(tournament, TournamentGames.open_game(tournament)))

func test_the_final_comes_last():
    tournament.rounds[0].games[0].result = "WHITE"
    tournament.final = {"round": 0, "table": 1, "white": 1, "black": 2, "result": "", "room": "FFFFFF"}
    check_equal("every game", 3, TournamentGames.games(tournament).size())
    check_equal("the final", "FFFFFF", TournamentGames.open_game(tournament).room)

func test_the_games_left_in_a_round():
    check_equal("both", 2, TournamentGames.left_in_round(tournament, 1))
    check_equal("not the one just ended in its room", 1, TournamentGames.left_in_round(tournament, 1, "AAAAAA"))
    tournament.rounds[0].games[1].result = "DRAW"
    check_equal("one ended", 0, TournamentGames.left_in_round(tournament, 1, "AAAAAA"))
    check_equal("the game of a room", 2, int(TournamentGames.game_in(tournament, "BBBBBB").table))

func test_the_rounds_that_follow():
    check("the second after the first", TournamentGames.round_follows(tournament, 1))
    check("the final after the last", !TournamentGames.round_follows(tournament, 2))
    check("nothing after the final", !TournamentGames.round_follows(tournament, 0))

func test_who_is_out_of_a_knockout():
    check("nobody in a swiss", !TournamentGames.knocked_out(tournament, "WIN_1", 2))
    tournament.format.system = "KNOCKOUT"
    check("the loser", TournamentGames.knocked_out(tournament, "WIN_1", 2))
    check("not the winner", !TournamentGames.knocked_out(tournament, "WIN_1", 1))
    check("white with a draw", TournamentGames.knocked_out(tournament, "DRAW", 1))
    check("both when both lost", TournamentGames.knocked_out(tournament, "BOTH_LOST", 1))

func test_the_names_and_the_score():
    check_equal("a player", "bruma", TournamentGames.name_of(tournament, 2))
    check_equal("nobody", "", TournamentGames.name_of(tournament, 9))
    check_equal("white wins", "1–0", TournamentGames.score("WIN_1"))
    check_equal("black wins", "0–1", TournamentGames.score("WIN_2"))
    check_equal("a draw", "½–½", TournamentGames.score("DRAW"))
    check_equal("both lost", "0–0", TournamentGames.score("BOTH_LOST"))

# A game watched from its first turn has nothing on its board yet
func test_when_a_game_opens():
    check("started", TournamentGames.opens({"type": "StartGame", "params": {}}))
    check("in play, the board still empty", TournamentGames.opens({"type": "StatusResponse", "status": {"state": "TURN_1"}}))
    check("a turn", TournamentGames.opens({"type": "Turn", "status": {"state": "TURN_2", "board": {"1": {"a": ["C2"]}}}}))
    check("not before it starts", !TournamentGames.opens({"type": "StatusResponse", "status": {"state": "NOT_STARTED"}}))
    check("over, with a board", TournamentGames.opens({"type": "StatusResponse", "status": {"state": "FINISHED", "board": {"1": {"a": ["C2"]}}}}))
    check("over without one, nothing to see", !TournamentGames.opens({"type": "StatusResponse", "status": {"state": "FINISHED"}}))
    check("not another message", !TournamentGames.opens({"type": "PlayerJoined", "params": {}}))
