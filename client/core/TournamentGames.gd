extends RefCounted

# The games of a tournament as the server sends it (TournamentStatus in
# Protocol.md): those of the rounds and the final, the one a player has to
# play, the one played in a room, and how many of a round are left. Pure, so
# that the lobby, the game and the tests read the tournament in the same way.

# The rounds of a knockout leave out whoever does not win
const KNOCKOUT = "KNOCKOUT"

# Every game of the tournament, the final last
static func games(tournament):
    var all = []
    for round_played in tournament.get("rounds", []):
        all += round_played.get("games", [])
    if tournament.get("final"):
        all.append(tournament.final)
    return all

# The game of this player that is still to be played, with its room, or null
static func open_game(tournament):
    var me = int(tournament.get("me", 0))

    if me == 0:
        return null

    for game in games(tournament):
        if me in [int(game.white), int(game.black)] and game.result == "" and game.get("room"):
            return game

    return null

# The game played in that room, or null
static func game_in(tournament, room):
    for game in games(tournament):
        if game.get("room", "") == room:
            return game

    return null

# The games of that round, 0 for the final, still to end, without the one
# played in that room, which may have ended before the tournament says so
static func left_in_round(tournament, round_number, room = ""):
    var left = 0

    for game in games(tournament):
        if int(game.round) == round_number and game.result == "" and game.get("room", "") != room:
            left += 1

    return left

# The seat of the player in the game, 1 for white and 2 for black, or 0
static func seat_in(tournament, game):
    var me = int(tournament.get("me", 0))

    if me != 0 and int(game.white) == me:
        return 1
    if me != 0 and int(game.black) == me:
        return 2
    return 0

# The name of a player, "" for one the tournament does not have
static func name_of(tournament, id):
    for entrant in tournament.get("entrants", []):
        if int(entrant.id) == int(id):
            return entrant.name
    return ""

# Whether there is another round after that one, not counting the final
static func round_follows(tournament, round_number):
    return round_number > 0 and round_number < int(tournament.get("format", {}).get("rounds", 0))

# Whether the result of a room leaves the player out of a knockout: a draw
# goes to black there
static func knocked_out(tournament, result, seat):
    if tournament.get("format", {}).get("system", "") != KNOCKOUT:
        return false

    var winner = 1 if result == "WIN_1" else 2 if result in ["WIN_2", "DRAW"] else 0
    return winner != seat

# The result of a room as the score of white and black
static func score(result):
    match result:
        "WIN_1":
            return "1–0"
        "WIN_2":
            return "0–1"
        "DRAW":
            return "½–½"
    return "0–0"

# Whether a message of the room of a game says it can be opened: in play,
# even with nothing on its board yet, which the server leaves out, or over
# with a board to review
static func opens(message):
    if message.type == "StartGame":
        return true

    if !(message.type in ["StatusResponse", "Turn"]):
        return false

    var status = message.get("status", {})
    var state = status.get("state", "")
    return state in ["TURN_1", "TURN_2"] or (state != "NOT_STARTED" and !status.get("board", {}).is_empty())
