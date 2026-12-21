extends Reference

# Chooses the turn of the bot on a BotBoard: a negamax search with alpha-beta
# pruning, deeper while there is time, over an evaluation that weighs above
# all how far each player is from a Londë, and then the count of flat
# ciryar, the nossi each one controls and the centre. A turn that wins is
# played at once, and the search goes on past its depth while one player has
# to stop a Londë that the other closes next, so it sees those threats.
# It avoids going back to a position it has already left.
#
# The rules of Cirya change the evaluation: a full nossë (as many stones as
# the board is wide) cannot be covered, so like a tampa or a hallacirya it is
# a wall in the way of the opponent. With Henneth Annûn a hallacirya not
# placed in its turn is lost.
#
# And it plays as the courtly Cirya, Aracirya, asks: bringing out the
# hallacirya first is a sign of weakness, so it holds it back while the
# opponent holds its own, and only brings it out first to win or not to lose.
# Once the opponent has brought out its hallacirya, it is free to bring out
# its own. With Henneth Annûn the rule says when each one comes out, and in
# its turn it has to come out: the bot only gives it up for ever when every
# sat for it loses the game and another turn does not, or loses it later
#
# choose() returns the turn. With slice set and a tree to wait on, it waits
# a frame after every slice of milliseconds of thinking, so the game does not
# freeze while it thinks, however many bots think at once in the client, and
# then it returns a GDScriptFunctionState to wait for

const Rules = preload("res://core/Rules.gd")

const WIN = 100000
const BLOCKED = 1000
# The value of being that far from a Londë: the squares still to fill
const ROAD = [WIN, 600, 160, 50, 16, 5, 2, 1, 0, 0, 0]
const FLAT = 22
const CONTROL = 6
const OWN_IN_STACK = 3
const PRISONER = 4
const CENTRE = 2
const HALLACIRYA_ON_BOARD = 30
const HALLACIRYA_LOST = 150
# Bringing out the hallacirya first: more than any better position is worth,
# far less than a lost game
const HALLACIRYA_FIRST = 500
# A lone flat cirya of the opponent that the player to move can cover, with
# nothing of the opponent next to it to take it back: almost a cirya won, as
# the search stops before it sees it taken
const HANGING = 18
# Going back to a position it has already left after one of its turns: less
# than a cirya, so it only breaks the tie between turns about as good
const REPEATED = 15
# Turns past the depth while the player to move has to stop a Londë that the
# other one closes next: only the turns that stop it are looked at
const EXTENSION = 2

# Turns ahead at most, and the time for them
var depth = 3
var time_limit = 1500
# The milliseconds it thinks before it waits a frame, 0 for never, and where
var slice = 0
var tree = null
var slice_ends = 0
# So that two games are not the same, it draws its turn among those about as
# good as the best: up to this many points worse (a flat cirya is worth
# FLAT) in its first turns, and half as many later. Never with a game won or
# lost in sight, nor with a Londë one sat from closing. 0 in the tests, where
# it always plays the best turn
var variety = 20
const FIRST_TURNS = 12
# Its own random numbers, from a new seed for every bot, as Godot starts its
# own from the same one every time
var rng = RandomNumberGenerator.new()

var me = 1
var nodes = 0
# The points a turn can be worse than the best and still be played, in this
# turn
var margin = 0
# The turn that cut the search short last at each level, tried first in the
# other positions of that level: a turn good against one reply is often good
# against its sisters
var killers = {}
# The sats next to each sat, by board size, worked out once
var neighbours = {}
# The positions it left after its turns in this game
var seen = {}
var deadline = 0
var out_of_time = false

func _init():
    rng.randomize()

func choose(board):
    var move = _choose(board)

    if move is GDScriptFunctionState:
        move = yield(move, "completed")

    board.play(move)
    seen[_key(board)] = true
    board.undo()
    return move

# The position as a key, to tell when it comes again
func _key(board):
    return str(board.stacks)

func _choose(board):
    me = board.player()

    # A new game, maybe a rematch with the same bot: nothing seen yet
    if board.opening():
        seen = {}
        return _opening(board)

    margin = _margin(board)
    var moves = board.moves()

    if !hallacirya_due(board):
        var found = _best(board, moves)

        if found is GDScriptFunctionState:
            found = yield(found, "completed")

        return found.move

    var placements = []
    var others = []

    for move in moves:
        if move.begins_with("H"):
            placements.append(move)
        else:
            others.append(move)

    var placed = _best(board, placements)

    if placed is GDScriptFunctionState:
        placed = yield(placed, "completed")

    if placed.value > -WIN / 2 or others.empty():
        return placed.move

    var other = _best(board, others)

    if other is GDScriptFunctionState:
        other = yield(other, "completed")

    # Lost either way, the turn that loses later: placing it is what loses
    return other.move if other.value > placed.value else placed.move

# How much worse than the best a turn can be in this position: nothing when
# a Londë is one sat from closing, for either player
func _margin(board):
    if variety <= 0 or distance(board, 1) <= 1 or distance(board, 2) <= 1:
        return 0

    return variety if board.turn <= FIRST_TURNS else variety / 2

# With Henneth Annûn, this is the turn of the hallacirya of the player to
# move, and it is still in its fleet
func hallacirya_due(board):
    var player = board.player()
    return board.henneth_annun and board.turn == Rules.hallacirya_turn(player) and board.fleets[player].hallaciryar > 0

# The best of those turns, deeper while there is time, and its value: WIN
# or more for a won game, -WIN / 2 or less for one the search sees lost
func _best(board, moves):
    nodes = 0
    killers = {}
    deadline = OS.get_ticks_msec() + time_limit
    out_of_time = false

    # A turn that ends the game won is played without thinking
    for move in moves:
        board.play(move)
        var result = board.result(me)
        board.undo()

        if result.over and result.winner == me:
            return {"move": move, "value": WIN}

    var ordered = _order(board, moves)
    var best = {"move": ordered[0], "value": 0, "close": []}

    for level in range(1, depth + 1):
        var found = _root(board, ordered, level)

        if found is GDScriptFunctionState:
            found = yield(found, "completed")

        # Out of time in the middle of a level, the turns it had looked at
        # by then, the best of the level before the first of them, are still
        # worth more than the level before
        if out_of_time and level > 1:
            if found.searched > 0:
                best = found
            break

        best = found
        ordered = found.order

    return _draw(best)

# One of the turns about as good as the best, the closer to it the likelier,
# unless the best one wins or the search sees the game lost
func _draw(best):
    var close = best.get("close", [])

    if margin <= 0 or close.size() < 2 or abs(best.value) >= WIN / 2:
        return {"move": best.move, "value": best.value}

    var weights = []
    var total = 0.0

    for pair in close:
        var weight = float(margin - (best.value - pair[0]) + 1)
        weights.append(weight)
        total += weight

    var at = rng.randf() * total

    for i in range(close.size()):
        at -= weights[i]

        if at <= 0:
            return {"move": close[i][1], "value": close[i][0]}

    return {"move": best.move, "value": best.value}

# The cirya of the opponent goes to a corner, as far as it can be from the
# centre where its owner would want it
func _opening(board):
    var size = board.size
    var corners = [0, size - 1, size * (size - 1), size * size - 1]

    var free = []

    for index in corners:
        if board.stacks[index].empty():
            free.append(index)

    if free:
        return board.square_name(free[rng.randi() % free.size() if variety > 0 else 0])

    return board.moves()[0]

# One search of the whole tree to that depth, from the best turns of the last
# one; it gives the best turn and the turns in their new order. A turn that
# cannot be better than the best one is cut short, and then its value is
# only a bound: the best turn only changes for one strictly better
func _root(board, moves, level):
    var scored = []
    var alpha = -WIN * 2
    var best = moves[0]
    var searched = 0

    for move in moves:
        board.play(move)
        # A turn up to the margin worse than the best gets its true value,
        # to draw among them
        var value = _negamax(board, level - 1, -WIN * 2, -(alpha - margin), 3 - me)

        if value is GDScriptFunctionState:
            value = yield(value, "completed")

        value = -value

        if seen.has(_key(board)):
            value -= REPEATED

        board.undo()

        # A turn whose search ran out of time has no value to trust
        if out_of_time and level > 1:
            break

        searched += 1
        scored.append([value, move])

        if value > alpha:
            alpha = value
            best = move

    scored.sort_custom(self, "_by_value")
    var order = [best]

    for pair in scored:
        if pair[1] != best:
            order.append(pair[1])

    for move in moves:
        if !order.has(move):
            order.append(move)

    var close = []

    for pair in scored:
        if pair[0] >= alpha - margin:
            close.append(pair)

    return {"move": best, "order": order, "value": alpha, "searched": searched, "close": close}

func _by_value(a, b):
    return a[0] > b[0]

# The value of the position for the player to move, looking that many turns
# ahead; the player who just moved may have ended the game
func _negamax(board, level, alpha, beta, player):
    nodes += 1

    if slice > 0 and tree and nodes % 8 == 0 and OS.get_ticks_msec() >= slice_ends:
        yield(tree, "idle_frame")
        slice_ends = OS.get_ticks_msec() + slice

    if nodes % 256 == 0 and OS.get_ticks_msec() > deadline:
        out_of_time = true

    var result = board.result(3 - player)

    if result.over:
        if result.winner == 0:
            return 0

        # Sooner wins and later losses are better
        return (WIN + level) if result.winner == player else -(WIN + level)

    if out_of_time:
        return evaluate(board, player)

    var blocking = false

    if level <= 0:
        var mine = distance(board, player)
        var theirs = distance(board, 3 - player)

        # Past the depth only while the other one closes a Londë next
        if level <= -EXTENSION or mine <= 1 or theirs != 1:
            return evaluate(board, player, mine, theirs)

        blocking = true

    var best = -(WIN + level)
    var moves = board.moves()
    var killer = killers.get(level)

    if killer and moves.has(killer):
        moves.erase(killer)
        moves.push_front(killer)

    for move in moves:
        board.play(move)

        # A turn that does not stop the Londë loses: nothing to look at
        if blocking and distance(board, 3 - player) <= 1:
            board.undo()
            continue

        var value = _negamax(board, level - 1, -beta, -alpha, 3 - player)

        if value is GDScriptFunctionState:
            value = yield(value, "completed")

        value = -value
        board.undo()

        if value > best:
            best = value

        alpha = max(alpha, value)

        if alpha >= beta:
            killers[level] = move
            break

    return best

# The turns in the order worth trying first: by what each one leaves at once
func _order(board, moves):
    var scored = []

    for move in moves:
        board.play(move)
        scored.append([-evaluate(board, 3 - me), move])
        board.undo()

    scored.sort_custom(self, "_by_value")
    var order = []

    for pair in scored:
        order.append(pair[1])

    return order

# How good the position is for the player to move, without looking ahead.
# It is the opposite for the other player, as negamax needs, but for the
# move: one empty square from a Londë, the player to move closes it
func evaluate(board, player, mine = -1, theirs = -1):
    var other = 3 - player

    if mine < 0:
        mine = distance(board, player)

    if mine <= 1 and board.fleets[player].ciryar > 0:
        return WIN / 2

    if theirs < 0:
        theirs = distance(board, other)

    # Two squares that each close a Londë of the other one cannot both be blocked
    if theirs == 1 and threats(board, other) >= 2:
        return -WIN / 2

    var value = ROAD[min(mine, ROAD.size() - 1)] - ROAD[min(theirs, ROAD.size() - 1)]

    # The count of flat ciryar matters more as the fleets run out
    var left = board.fleets[1].ciryar + board.fleets[2].ciryar
    var full = Rules.fleet(board.size)[0] * 2
    var flats = (board.flat_count(player) - board.flat_count(other)) * FLAT * (1.0 + 2.0 * (1.0 - float(left) / full))
    value += flats

    var centre = (board.size - 1) / 2.0

    for index in range(board.stacks.size()):
        var stack = board.stacks[index]

        if stack.empty():
            continue

        var top = int(stack.back()[1])
        var side = 1 if top == player else -1
        var own = 0

        for stone in stack:
            if int(stone[1]) == top:
                own += 1

        value += side * (CONTROL + own * OWN_IN_STACK + (stack.size() - own) * PRISONER)
        var away = abs(index / board.size - centre) + abs(index % board.size - centre)
        value += side * CENTRE * max(0, 2 - away)

        if stack.back()[0] == "H":
            value += side * HALLACIRYA_ON_BOARD

    if hanging(board, player):
        value += HANGING

    # The courtly way: whoever brought out the hallacirya first pays for it
    if brought_out_first(board, player):
        value -= HALLACIRYA_FIRST
    elif brought_out_first(board, other):
        value += HALLACIRYA_FIRST

    # With Henneth Annûn, a hallacirya still in the fleet after its turn is lost
    if board.henneth_annun:
        for each in [player, other]:
            if board.turn > Rules.hallacirya_turn(each) and board.fleets[each].hallaciryar > 0:
                value -= HALLACIRYA_LOST if each == player else -HALLACIRYA_LOST

    return value

# Whether the player can cover a lone flat cirya of the opponent from a sat
# next to it, and the opponent has nothing else next to it to take it back
func hanging(board, player):
    var near = _neighbours(board.size)
    var lone = "C" + str(3 - player)

    for index in range(board.stacks.size()):
        var stack = board.stacks[index]

        if stack.size() != 1 or stack[0] != lone:
            continue

        var attacked = false
        var defended = false

        for next in near[index]:
            var other = board.stacks[next]

            if other.empty():
                continue

            if int(other.back()[1]) == player:
                attacked = true
            else:
                defended = true

        if attacked and !defended:
            return true

    return false

# The player has brought out a hallacirya while the opponent keeps all its
# own. With Henneth Annûn the rule says when each one comes out
func brought_out_first(board, player):
    if board.henneth_annun:
        return false

    var full = Rules.fleet(board.size)[1]
    return board.fleets[player].hallaciryar < full and board.fleets[3 - player].hallaciryar == full

# The empty squares where a cirya of the player would close a Londë
func threats(board, player):
    var count = 0

    for index in range(board.stacks.size()):
        if board.stacks[index].empty():
            board.stacks[index] = ["C" + str(player)]

            if distance(board, player) == 0:
                count += 1

            board.stacks[index] = []

    return count

# The squares the player still has to fill to make a Londë: the shortest way
# between two opposite sides, where its own squares cost nothing, empty ones
# one, and stacks of the opponent that can be covered two. A tampa, a
# hallacirya or a full nossë of the opponent cannot be crossed
func distance(board, player):
    var size = board.size
    var costs = []

    for index in range(board.stacks.size()):
        costs.append(_cost(board, index, player))

    return int(min(_shortest(costs, size, true), _shortest(costs, size, false)))

func _cost(board, index, player):
    var stack = board.stacks[index]

    if stack.empty():
        return 1

    var top = stack.back()

    if top[0] != "T" and int(top[1]) == player:
        return 0

    if top[0] == "H" or (top[0] == "T" and int(top[1]) != player):
        return BLOCKED

    if !board.unlimited and stack.size() >= board.size:
        return BLOCKED

    return 2

# A shortest path from one side to the other, by rank or by file: costs are
# 0, 1, 2 or blocked, and the queue is small enough to take the cheapest
# first by looking at all of it
func _shortest(costs, size, by_rank):
    var near = _neighbours(size)
    var best = []
    best.resize(costs.size())

    for i in range(costs.size()):
        best[i] = BLOCKED

    var queue = []

    for i in range(size):
        var index = i if by_rank else i * size

        if costs[index] < BLOCKED:
            best[index] = costs[index]
            queue.append(index)

    var answer = BLOCKED
    var last = size - 1

    while queue:
        var at = 0

        for i in range(1, queue.size()):
            if best[queue[i]] < best[queue[at]]:
                at = i

        var index = queue[at]
        queue.remove(at)
        var here = best[index]

        # Nothing cheaper can come after the cheapest of the queue
        if here >= answer:
            break

        if (index / size if by_rank else index % size) == last:
            answer = here
            continue

        for next in near[index]:
            var cost = here + costs[next]

            if cost < best[next]:
                best[next] = cost
                queue.append(next)

    return answer

# The sats next to each one, orthogonally
func _neighbours(size):
    if !neighbours.has(size):
        var all = []

        for index in range(size * size):
            var row = index / size
            var column = index % size
            var near = []

            for step in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
                var next_row = row + step[0]
                var next_column = column + step[1]

                if next_row >= 0 and next_column >= 0 and next_row < size and next_column < size:
                    near.append(next_row * size + next_column)

            all.append(near)

        neighbours[size] = all

    return neighbours[size]
