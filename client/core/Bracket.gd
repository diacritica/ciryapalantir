extends RefCounted

# The bracket of a knockout, built again from what the server sends of it
# (TournamentStatus in Protocol.md), which has no bracket of its own: the
# players in their seed order, the games of each round and the final. It
# places them as the server does (knockoutRound in
# server/internal/tournament/pairing.go), so that the two best seeds can only
# meet in the final. Pure, so that the screens and the tests read it alike.
#
# The bracket is a list of columns, one for each round and the last for the
# final, and each column a list of matches. A match is a dictionary with:
#   white, black  the ids of its players, NOBODY for an empty place and
#                 UNKNOWN for one that waits for a game still to end
#   state         "Done", "Live" or "Upcoming"
#   winner        the id of whoever goes on, NOBODY while nobody does
#   game          the game of the server, null for one not paired yet
#   bye           true when only one player is in it, and goes on unplayed

# An empty place: the bracket has more places than players, or both players
# of the game before lost it
const NOBODY = 0
# A place that waits for the winner of a game still to end
const UNKNOWN = -1

const KNOCKOUT = "KNOCKOUT"

# The names of the columns from the end, by the matches they have
const COLUMN_NAMES = {1: "Final", 2: "Semifinal", 4: "Cuartos", 8: "Octavos", 16: "Dieciseisavos", 32: "Treintaidosavos"}


static func is_knockout(tournament):
    return tournament.get("format", {}).get("system", "") == KNOCKOUT


# How many times the players can be halved until one is left: 3 for 5 to 8
static func halvings(players):
    var count = 0
    while (1 << count) < players:
        count += 1
    return count


# The players in the places of a bracket for the next power of two, with
# NOBODY where there is nobody: 1 meets the last seed, and 1 and 2 are in
# opposite halves
static func seeded(ids):
    var size = 1 << halvings(ids.size())
    var order = [1]
    while order.size() < size:
        var next = []
        for place in order:
            next.append(place)
            next.append(2 * order.size() + 1 - place)
        order = next
    var slots = []
    for place in order:
        slots.append(ids[place - 1] if place <= ids.size() else NOBODY)
    return slots


# Who goes on from a game over: white when it wins, black when it wins or
# draws, which it gets for not starting, and nobody when neither got ready
static func winner_of(game):
    match game.get("result", ""):
        "WHITE":
            return int(game.white)
        "BLACK", "DRAW":
            return int(game.black)
        "NOBODY":
            return NOBODY
    return UNKNOWN


static func build(tournament):
    var ids = []
    for entrant in tournament.get("entrants", []):
        ids.append(int(entrant.id))
    var columns = []
    if ids.size() < 2:
        return columns

    var rounds = tournament.get("rounds", [])
    var slots = seeded(ids)
    var number = 0
    while slots.size() >= 2:
        number += 1
        var final = slots.size() == 2
        var games = []
        if final:
            if tournament.get("final"):
                games = [tournament.final]
        elif number <= rounds.size():
            games = rounds[number - 1].get("games", [])

        var column = []
        var next = []
        for i in range(0, slots.size(), 2):
            var pairing = _match(slots[i], slots[i + 1], games)
            column.append(pairing)
            next.append(pairing.winner if pairing.state == "Done" else UNKNOWN)
        columns.append(column)
        slots = next
    return columns


# The match of two places, with its game when the server has paired it
static func _match(one, other, games):
    var pairing = {"white": one, "black": other, "state": "Upcoming", "winner": NOBODY, "game": null, "bye": false}
    if one == UNKNOWN or other == UNKNOWN:
        return pairing

    # A place with nobody: the other goes on unplayed, or nobody does
    if one == NOBODY or other == NOBODY:
        pairing.state = "Done"
        pairing.winner = other if one == NOBODY else one
        pairing.bye = pairing.winner != NOBODY
        return pairing

    for game in games:
        var players = [int(game.white), int(game.black)]
        if one in players and other in players:
            pairing.game = game
            pairing.white = players[0]
            pairing.black = players[1]
            pairing.state = "Live" if game.get("result", "") == "" else "Done"
            if pairing.state == "Done":
                pairing.winner = winner_of(game)
    return pairing


# The name of a column by the matches it has, "" for one with more than any
# name: Final, Semifinal, Cuartos...
static func column_name(column):
    return COLUMN_NAMES.get(column.size(), "")


# How far the player has got: the column of its last match, with whether it
# is still in, and whether it won the tournament. Null for whoever is not in
# the bracket
static func reach_of(columns, id):
    var reach = null
    for i in columns.size():
        for pairing in columns[i]:
            if id in [pairing.white, pairing.black]:
                reach = {"column": i, "still_in": pairing.state != "Done" or pairing.winner == id, "champion": false}
    if reach and reach.column == columns.size() - 1 and columns[-1][0].state == "Done":
        reach.champion = columns[-1][0].winner == id
    return reach


# The games the player has won
static func wins_of(columns, id):
    var wins = 0
    for column in columns:
        for pairing in column:
            if pairing.game != null and pairing.state == "Done" and pairing.winner == id:
                wins += 1
    return wins
