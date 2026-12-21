extends "res://tests/TestCase.gd"

# The bot chooses its turns: it wins when it can, blocks the Londë of the
# opponent, opens in a corner and plays its hallacirya in its turn

const Bot = preload("res://core/Bot.gd")
const BotBoard = preload("res://core/BotBoard.gd")

var bot
var board

func setup():
    bot = Bot.new()
    bot.variety = 0
    bot.time_limit = 5000

func position(stacks, turn = 3):
    board = BotBoard.new(5)

    for name in stacks:
        board.stacks[board._index(name)] = stacks[name]

    board.turn = turn
    return board

func test_opening_in_a_corner():
    board = BotBoard.new(5)
    check_equal("a corner", true, ["a1", "e1", "a5", "e5"].has(bot.choose(board)))

# White has four on the third rank: it closes it
func test_wins_in_one():
    position({"a3": ["C1"], "b3": ["C1"], "c3": ["C1"], "d3": ["C1"], "a1": ["C2"], "b1": ["C2"]})
    var move = bot.choose(board)
    board.play(move)
    check_equal("%s wins" % move, {"over": true, "winner": 1, "condition": "LONDI"}, board.result(1))

# Black threatens to close the second rank on e2: white stops it
func test_blocks_a_londe():
    position({"a2": ["C2"], "b2": ["C2"], "c2": ["C2"], "d2": ["C2"], "a5": ["C1"], "c5": ["C1"]})
    var move = bot.choose(board)
    board.play(move)
    var lost = false

    for answer in board.moves():
        board.play(answer)

        if board.result(2).over and board.result(2).winner == 2:
            lost = true

        board.undo()

    check_equal("after %s black cannot win at once" % move, false, lost)

# A full nossë of the opponent is a wall: the road goes round it
func test_full_nosse_is_a_wall():
    position({"a3": ["C1"], "b3": ["C1"], "d3": ["C1"], "e3": ["C1"], "c3": ["C1", "C1", "C1", "C2", "C2"]})
    check_equal("white still needs to go round", 3, bot.distance(board, 1))
    board.stacks[board._index("c3")] = ["C1", "C2"]
    check_equal("but a small one can be covered", 2, bot.distance(board, 1))
    board.unlimited = true
    board.stacks[board._index("c3")] = ["C1", "C1", "C1", "C2", "C2"]
    check_equal("and so can a big one with T4K", 2, bot.distance(board, 1))

func test_distance():
    position({})
    check_equal("an empty board, five squares", 5, bot.distance(board, 1))
    position({"a1": ["C1"], "b1": ["H1"], "c1": ["T1"]})
    # Its own tampa has to move or be flattened to be in a Londë: it costs two
    check_equal("its own tampa is not in a Londë", 4, bot.distance(board, 1))
    position({"a1": ["C1"], "b1": ["C1"], "c1": ["C1"], "d1": ["C1"], "e1": ["C1"]})
    check_equal("a Londë", 0, bot.distance(board, 1))

# With Henneth Annûn black places its hallacirya in its 16th turn
func test_hallacirya_in_its_turn():
    position({"a1": ["C2"], "e5": ["C1"], "c3": ["C2"]}, 32)
    board.henneth_annun = true
    var move = bot.choose(board)
    check_equal("%s is the hallacirya" % move, "H", move[0])

# Three games of a tournament of bots, up to the 16th turn of black, when it
# did not play its hallacirya: with every sat safe for it, with only one, and
# with none
const ALL_SAFE = "a1 a5 d5 e5 d5> c5 d5 b5 d4 c5> b4 c4 e4 c4> e4< Tc4 2d4+2 b5< a3 d1 b3 c1 Tb1 c2 b1> a4 b4< c4> c5 d4+ c3"
const ONE_SAFE = "e5 e1 b1 d1 b5 b3 b2 b3- b1+ Tb3 d2 b3- d2- a1 d3 4b2>22 b3 c3 d3< a3 a5 a3> 2c3<2 Tb1 c5 2d2-2 c4 d4 e4 d4> 4b3>13"
const NONE_SAFE = "e1 a1 a2 a5 b5 e4 a3 a5> a4 Ta5 c4 a5- c3 2a4-2 c2 c5 e3 e4- e5 b2 a2> d4 c4> d5 b1 d5> d5 c5> c4 2e3<11 c4-"

func played(moves):
    board = BotBoard.new(5)
    board.henneth_annun = true
    for move in moves.split(" "):
        board.play(move)
    return board

# Whether the player to move can close a Londë, or win otherwise, at once
func wins_at_once(position):
    var player = position.player()
    for move in position.moves():
        position.play(move)
        var result = position.result(player)
        position.undo()
        if result.over and result.winner == player:
            return true
    return false

# The rule asks for the hallacirya in its turn, even when another turn looks
# better, as the nossë that took three ciryar in that game
func test_the_hallacirya_comes_out_in_its_turn():
    played(ALL_SAFE)
    var move = bot.choose(board)
    check_equal("%s is the hallacirya" % move, "H", move[0])

func test_on_the_only_sat_that_does_not_lose():
    played(ONE_SAFE)
    var move = bot.choose(board)
    check_equal("%s is the hallacirya" % move, "H", move[0])
    board.play(move)
    check("%s does not give the opponent its Londë" % move, !wins_at_once(board))

# Every sat for it lets the opponent close its Londë: the bot gives it up for
# ever, with a turn that does not lose
func test_given_up_only_when_it_loses():
    played(NONE_SAFE)
    check("every sat for the hallacirya loses", _every_placement_loses())
    var move = bot.choose(board)
    check("%s is not the hallacirya" % move, move[0] != "H")
    board.play(move)
    check("%s does not lose at once" % move, !wins_at_once(board))

func _every_placement_loses():
    for move in board.moves():
        if move[0] == "H":
            board.play(move)
            var lost = wins_at_once(board)
            board.undo()
            if !lost:
                return false
    return true

# The courtly way: the hallacirya stays in the fleet while the opponent keeps
# its own, as in the game where it came out in the second turn of black
func test_does_not_bring_out_the_hallacirya_first():
    board = BotBoard.new(5)

    for move in ["a5", "e5", "e4"]:
        board.play(move)

    var move = bot.choose(board)
    check("%s is not the hallacirya" % move, move[0] != "H")

    # Whoever brings it out first pays for it; once both are out, nobody does
    board.play("He3")
    check_equal("black brought it out first", true, bot.brought_out_first(board, 2))
    check_equal("not white", false, bot.brought_out_first(board, 1))
    board.play("Hc3")
    check_equal("both out, nobody pays", false, bot.brought_out_first(board, 2) or bot.brought_out_first(board, 1))
    board.henneth_annun = true
    board.undo()
    check_equal("with Henneth Annûn the rule decides", false, bot.brought_out_first(board, 2))

# Once white has brought out its hallacirya, black is free to bring out its
# own: the evaluation no longer holds it back
func test_free_once_the_opponent_brought_it_out():
    board = BotBoard.new(5)

    for move in ["a5", "e5", "He4"]:
        board.play(move)

    board.play("Hc3")
    check_equal("black does not pay for it", false, bot.brought_out_first(board, 2))
    check_equal("white still would, had black not answered", true, _first_without_answer())

func _first_without_answer():
    var other = BotBoard.new(5)

    for move in ["a5", "e5", "He4"]:
        other.play(move)

    return bot.brought_out_first(other, 1)

# But it brings it out first when that wins
func test_brings_it_out_first_to_win():
    position({"a3": ["C1"], "b3": ["C1"], "c3": ["C1"], "d3": ["C1"], "a1": ["C2"], "b1": ["C2"]})
    board.fleets[1].ciryar = 0
    board.fleets[2].ciryar = 0
    # Only the hallacirya is left: on e3 it closes the Londë, and anywhere it
    # empties the fleet of white, which wins the count
    var move = bot.choose(board)
    board.play(move)
    check("%s brings out the hallacirya and wins" % move, move[0] == "H" and board.result(1).over and board.result(1).winner == 1)

# Against random turns it wins, and every turn it plays is legal
func test_beats_random_turns():
    seed(3)
    bot.depth = 1
    var wins = 0

    for game in range(4):
        board = BotBoard.new(5)
        var result = {"over": false}

        while !result.over and board.turn < 200:
            var mover = board.player()
            var move = ""

            if mover == 1:
                move = bot.choose(board)
                check("game %d: %s is legal" % [game, move], board.moves().has(move))
            else:
                var moves = board.moves()
                move = moves[randi() % moves.size()]

            board.play(move)
            result = board.result(mover)

        if result.over and result.winner == 1:
            wins += 1

    check_equal("it wins every game", 4, wins)

# A lone cirya of white next to a cirya of black, with nothing of white
# around to take it back: black covers it
func test_a_lone_cirya_is_hanging():
    position({"c3": ["C1"], "c4": ["C2"]})
    check("black can cover it", bot.hanging(board, 2))
    board.stacks[board._index("b3")] = ["C1"]
    check("not with another of white next to it", !bot.hanging(board, 2))
