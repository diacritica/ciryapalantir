package tournament

import "slices"

// Result is how a game of the tournament ended, or that it has not yet
type Result string

const (
	Pending   Result = ""
	WhiteWins Result = "WHITE"
	BlackWins Result = "BLACK"
	Drawn     Result = "DRAW"
)

// Game is a game of a round or the final. White plays Ninquë, player 1 of
// its room, and black Morqua, player 2
type Game struct {
	// 0 is the final
	Round  int    `json:"round"`
	Table  int    `json:"table"`
	White  int    `json:"white"`
	Black  int    `json:"black"`
	Result Result `json:"result"`
	// The room where it is played, which the server gives it
	Room string `json:"room,omitempty"`
}

// Winner is the entrant who wins the game, or goes on in a knockout. A draw
// goes to black, which in exchange has not started: so a knockout and the
// final always have someone who goes on
func (g *Game) Winner() int {
	if g.Result == WhiteWins {
		return g.White
	}

	return g.Black
}

// Round is a round before the final
type Round struct {
	Number int     `json:"number"`
	Games  []*Game `json:"games"`
	// Who has no game in this round: in a Swiss tournament or a league with
	// odd players, one; in the first round of a knockout, the best seeds
	// when the players are not a power of two
	Byes []int `json:"byes"`
}

func (r *Round) over() bool {
	for _, g := range r.Games {
		if g.Result == Pending {
			return false
		}
	}

	return true
}

// Progress tells what a result has made happen
type Progress struct {
	// The games that start now: those of the next round, or the final
	Started []*Game
	// The tournament is over, and this is its champion
	Champion *Entrant
}

// Start closes the lobby and plays the first round with the players there
// are. Only the organizer can, with at least MinPlayers
func (t *Tournament) Start(user User) (Progress, error) {
	if err := t.checkOrganizer(user); err != nil {
		return Progress{}, err
	}

	switch {
	case t.state != Lobby:
		return Progress{}, refuse(CodeStarted, "the tournament has already started")
	case len(t.entrants) < MinPlayers:
		return Progress{}, refuse(CodeTooFew, "a tournament needs at least %d players", MinPlayers)
	}

	t.format.Rounds = t.roundsFor(len(t.entrants))
	t.state = Rounds

	if t.format.System == League {
		t.schedule = roundRobin(t.ids())
	}

	return Progress{Started: t.nextRound()}, nil
}

// Record sets the result of a game that is being played, and plays what
// comes after when it was the last one of its round
func (t *Tournament) Record(round, table int, result Result) (Progress, error) {
	if t.state != Rounds && t.state != Final {
		return Progress{}, refuse(CodeNotStarted, "no game is being played")
	}

	if result != WhiteWins && result != BlackWins && result != Drawn {
		return Progress{}, refuse(CodeBadRequest, "%q is not a result", result)
	}

	g, ok := t.game(round, table)

	if !ok || g.Result != Pending {
		return Progress{}, refuse(CodeNoGame, "there is no game %d of round %d being played", table, round)
	}

	g.Result = result

	if t.state == Final {
		t.state = Finished
		t.champion = t.entrant(g.Winner())
		return Progress{Champion: t.champion}, nil
	}

	current := t.rounds[len(t.rounds)-1]

	if !current.over() {
		return Progress{}, nil
	}

	if len(t.rounds) < t.format.Rounds {
		return Progress{Started: t.nextRound()}, nil
	}

	return Progress{Started: []*Game{t.startFinal()}}, nil
}

// The game being played in that round and table. The final is round 0
func (t *Tournament) game(round, table int) (*Game, bool) {
	if round == 0 {
		return t.final, t.final != nil && table == 1
	}

	if t.state != Rounds || round != len(t.rounds) {
		return nil, false
	}

	for _, g := range t.rounds[round-1].Games {
		if g.Table == table {
			return g, true
		}
	}

	return nil, false
}

// Pairs the next round and gives its games
func (t *Tournament) nextRound() []*Game {
	number := len(t.rounds) + 1
	var pairs []pair
	var byes []int

	switch t.format.System {
	case League:
		pairs, byes = t.schedule[number-1], nil

		// The player who meets nobody in a league with odd players rests
		for _, id := range t.ids() {
			if !slices.ContainsFunc(pairs, func(p pair) bool { return p.white == id || p.black == id }) {
				byes = append(byes, id)
			}
		}
	case Knockout:
		pairs, byes = t.knockoutRound(number)
	default:
		pairs, byes = t.swissRound()
	}

	round := &Round{Number: number, Byes: byes}

	if round.Byes == nil {
		round.Byes = make([]int, 0)
	}

	for i, p := range pairs {
		round.Games = append(round.Games, &Game{Round: number, Table: i + 1, White: p.white, Black: p.black})
	}

	t.rounds = append(t.rounds, round)
	return round.Games
}

// The two first meet in the final, and the first plays white
func (t *Tournament) startFinal() *Game {
	var first, second int

	if t.format.System == Knockout {
		left := t.stillIn()
		first, second = left[0], left[1]

		if t.seed(second) < t.seed(first) {
			first, second = second, first
		}
	} else {
		standings := t.Standings()
		first, second = standings[0].ID, standings[1].ID
	}

	t.state = Final
	t.final = &Game{Round: 0, Table: 1, White: first, Black: second}
	return t.final
}

// The ids of the players, in their seed order
func (t *Tournament) ids() []int {
	ids := make([]int, len(t.entrants))

	for i, e := range t.entrants {
		ids[i] = e.ID
	}

	return ids
}

// The place of the player in the order they came in, the best seed first
func (t *Tournament) seed(id int) int {
	return slices.IndexFunc(t.entrants, func(e *Entrant) bool { return e.ID == id })
}

func (t *Tournament) entrant(id int) *Entrant {
	for _, e := range t.entrants {
		if e.ID == id {
			return e
		}
	}

	return nil
}

// Every game played or being played in the rounds, in order
func (t *Tournament) games() []*Game {
	var games []*Game

	for _, r := range t.rounds {
		games = append(games, r.Games...)
	}

	return games
}
