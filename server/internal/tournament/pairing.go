package tournament

import (
	"cmp"
	"slices"
)

// Two players who meet, and their colours
type pair struct {
	white, black int
}

// Steps the search for a Swiss round without repeated games can take before
// it gives up and lets two players meet again. It only gets there with many
// more rounds than recommended
const swissBudget = 100_000

// Standing is the place of a player in the tournament
type Standing struct {
	ID     int     `json:"id"`
	Name   string  `json:"name"`
	Points float64 `json:"points"`
	// Buchholz: the points of the opponents, which separates players with
	// the same points by how hard their games were
	Tiebreak float64 `json:"tiebreak"`
	Played   int     `json:"played"`
}

// What a win and a draw give. In a Swiss tournament a win is 2 points, a
// draw 1 and a loss nothing, and so is the rest of a round, as a win. In a
// league a win is a point and a draw half, and everyone rests the same, which
// gives nothing
func (t *Tournament) scoring() (win, draw float64) {
	if t.format.System == Swiss {
		return 2, 1
	}

	return 1, 0.5
}

// Standings are the players by points, then by tiebreak, then by seed. Only
// the rounds count, not the final
func (t *Tournament) Standings() []Standing {
	win, draw := t.scoring()
	points := make(map[int]float64)
	played := make(map[int]int)
	opponents := make(map[int][]int)

	for _, g := range t.games() {
		if g.Result == Pending {
			continue
		}

		played[g.White]++
		played[g.Black]++
		opponents[g.White] = append(opponents[g.White], g.Black)
		opponents[g.Black] = append(opponents[g.Black], g.White)

		switch g.Result {
		case WhiteWins:
			points[g.White] += win
		case BlackWins:
			points[g.Black] += win
		case Drawn:
			points[g.White] += draw
			points[g.Black] += draw
		}
	}

	if t.format.System == Swiss {
		for _, r := range t.rounds {
			for _, id := range r.Byes {
				points[id] += win
			}
		}
	}

	standings := make([]Standing, len(t.entrants))
	seed := make(map[int]int)

	for i, e := range t.entrants {
		seed[e.ID] = i
		standings[i] = Standing{ID: e.ID, Name: e.Name, Points: points[e.ID], Played: played[e.ID]}

		for _, o := range opponents[e.ID] {
			standings[i].Tiebreak += points[o]
		}
	}

	slices.SortStableFunc(standings, func(a, b Standing) int {
		return cmp.Or(
			cmp.Compare(b.Points, a.Points),
			cmp.Compare(b.Tiebreak, a.Tiebreak),
			cmp.Compare(seed[a.ID], seed[b.ID]),
		)
	})

	return standings
}

// The next round of a Swiss tournament: the players in the order of the
// standings, each with the first one below that it has not met yet. With odd
// players the last one that has not rested yet rests
func (t *Tournament) swissRound() ([]pair, []int) {
	var order []int

	for _, s := range t.Standings() {
		order = append(order, s.ID)
	}

	var byes []int

	if len(order)%2 == 1 {
		rested := make(map[int]bool)

		for _, r := range t.rounds {
			for _, id := range r.Byes {
				rested[id] = true
			}
		}

		bye := len(order) - 1

		for i := len(order) - 1; i >= 0; i-- {
			if !rested[order[i]] {
				bye = i
				break
			}
		}

		byes = []int{order[bye]}
		order = slices.Delete(order, bye, bye+1)
	}

	met := make(map[pair]bool)

	for _, g := range t.games() {
		met[pair{g.White, g.Black}] = true
		met[pair{g.Black, g.White}] = true
	}

	// Two players who both need the same colour cannot meet, as long as
	// there is another way
	balance := t.balances()
	clash := func(a, b int) bool {
		return met[pair{a, b}] || (balance[a] >= 2 && balance[b] >= 2) || (balance[a] <= -2 && balance[b] <= -2)
	}

	matches, ok := pairUp(order, clash)

	if !ok {
		matches, _ = pairUp(order, func(a, b int) bool { return met[pair{a, b}] })
	}

	pairs := make([]pair, len(matches))

	for i, m := range matches {
		pairs[i] = t.colours(m[0], m[1])
	}

	return pairs, byes
}

// Pairs the players in order, each with the first one below it that it can
// meet, going back when a choice leaves someone without an opponent. When
// that is impossible, or too long to find, it pairs them in order and ok is
// false
func pairUp(ids []int, met func(a, b int) bool) (pairs [][2]int, ok bool) {
	used := make([]bool, len(ids))
	steps := 0

	var search func() bool
	search = func() bool {
		first := slices.Index(used, false)

		if first < 0 {
			return true
		}

		used[first] = true

		for second := first + 1; second < len(ids); second++ {
			if used[second] || met(ids[first], ids[second]) {
				continue
			}

			if steps++; steps > swissBudget {
				break
			}

			used[second] = true
			pairs = append(pairs, [2]int{ids[first], ids[second]})

			if search() {
				return true
			}

			pairs = pairs[:len(pairs)-1]
			used[second] = false
		}

		used[first] = false
		return false
	}

	if search() {
		return pairs, true
	}

	pairs = pairs[:0]

	for i := 0; i+1 < len(ids); i += 2 {
		pairs = append(pairs, [2]int{ids[i], ids[i+1]})
	}

	return pairs, false
}

// White goes to whoever has played it fewer times than black, and when both
// are even, the first one gets the colour it did not have last time
func (t *Tournament) colours(first, second int) pair {
	balance := t.balances()
	last := make(map[int]Result)

	for _, g := range t.games() {
		last[g.White], last[g.Black] = WhiteWins, BlackWins
	}

	switch {
	case balance[first] < balance[second]:
		return pair{first, second}
	case balance[second] < balance[first]:
		return pair{second, first}
	case last[first] == WhiteWins:
		return pair{second, first}
	}

	return pair{first, second}
}

// The whites of each player minus its blacks
func (t *Tournament) balances() map[int]int {
	balance := make(map[int]int)

	for _, g := range t.games() {
		balance[g.White]++
		balance[g.Black]--
	}

	return balance
}

// Every round of a league, by the circle method: one player stays and the
// others turn around it, so everybody meets everybody once. With odd players
// a ghost makes them even, and whoever meets it rests. White goes to whoever
// has had it fewer times, and when they are even, to whoever had black last
func roundRobin(ids []int) [][]pair {
	const ghost = 0
	players := slices.Clone(ids)

	if len(players)%2 == 1 {
		players = append(players, ghost)
	}

	n := len(players)
	rounds := make([][]pair, n-1)
	balance := make(map[int]int)
	lastWhite := make(map[int]bool)

	for r := range rounds {
		for i := 0; i < n/2; i++ {
			a, b := players[i], players[n-1-i]

			if a == ghost || b == ghost {
				continue
			}

			if balance[b] < balance[a] || (balance[a] == balance[b] && lastWhite[a] && !lastWhite[b]) {
				a, b = b, a
			}

			balance[a]++
			balance[b]--
			lastWhite[a], lastWhite[b] = true, false
			rounds[r] = append(rounds[r], pair{a, b})
		}

		last := players[n-1]
		copy(players[2:], players[1:n-1])
		players[1] = last
	}

	return rounds
}

// The next round of a knockout. The first round puts the players in a
// bracket by seed, so the two best can only meet in the final, and when they
// are not a power of two the best seeds go straight to the second round.
// Then each winner meets the winner of the game next to it
func (t *Tournament) knockoutRound(number int) ([]pair, []int) {
	if number == 1 {
		t.bracket = seeded(t.ids())
	} else {
		t.bracket = t.advance(t.bracket)
	}

	var pairs []pair
	var byes []int
	seed := make(map[int]int)

	for i, id := range t.ids() {
		seed[id] = i
	}

	for i := 0; i+1 < len(t.bracket); i += 2 {
		a, b := t.bracket[i], t.bracket[i+1]

		switch {
		case a == 0 && b == 0:
		case a == 0:
			byes = append(byes, b)
		case b == 0:
			byes = append(byes, a)
		case seed[a] < seed[b]:
			pairs = append(pairs, pair{a, b})
		default:
			pairs = append(pairs, pair{b, a})
		}
	}

	return pairs, byes
}

// Who goes on from each pair of places of the bracket
func (t *Tournament) advance(slots []int) []int {
	next := make([]int, len(slots)/2)
	last := t.rounds[len(t.rounds)-1]

	for i := range next {
		a, b := slots[2*i], slots[2*i+1]

		switch {
		case a == 0:
			next[i] = b
		case b == 0:
			next[i] = a
		default:
			for _, g := range last.Games {
				if (g.White == a && g.Black == b) || (g.White == b && g.Black == a) {
					next[i] = g.Winner()
				}
			}
		}
	}

	return next
}

// Who is still in the knockout after its last round
func (t *Tournament) stillIn() []int {
	var left []int

	for _, id := range t.advance(t.bracket) {
		if id != 0 {
			left = append(left, id)
		}
	}

	return left
}

// The players in the places of a bracket for the next power of two, with 0
// where there is nobody
func seeded(ids []int) []int {
	size := 1 << halvings(len(ids))
	order := []int{1}

	for len(order) < size {
		var next []int

		for _, s := range order {
			next = append(next, s, 2*len(order)+1-s)
		}

		order = next
	}

	slots := make([]int, size)

	for i, s := range order {
		if s <= len(ids) {
			slots[i] = ids[s-1]
		}
	}

	return slots
}
