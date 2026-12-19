package app

import (
	"fmt"
	"time"

	"cirya.me/server/internal/cirya"
	"cirya.me/server/internal/tournament"
)

// GameRecord is a game as it is kept: enough to bring it back as it was,
// and to see it again, move by move, once it is over
type GameRecord struct {
	Config GameConfig        `json:"config"`
	Seats  map[int]SavedSeat `json:"seats"`
	State  GameState         `json:"state"`
	Moves  []string          `json:"moves"`
	// Milliseconds on each clock after the last move, and whose clock runs
	Clocks  map[int]int64 `json:"clocks,omitempty"`
	Running int           `json:"running,omitempty"`
	// A game of a tournament, and whether it ended because a player, or
	// both, did not get ready
	Fixed     bool `json:"fixed,omitempty"`
	Forfeited bool `json:"forfeited,omitempty"`
	// How it ended, once it has
	Condition cirya.WinCondition `json:"condition,omitempty"`
}

// SavedSeat is a seat with its user
type SavedSeat struct {
	User  ID     `json:"user"`
	Name  string `json:"name"`
	Color string `json:"color"`
	Ready bool   `json:"ready"`
}

// RoomRecord is a room as it is kept: its game, and the tournament it
// belongs to, if any
type RoomRecord struct {
	Code ID `json:"code"`
	// Empty for a game outside tournaments
	Tournament ID         `json:"tournament,omitempty"`
	Round      int        `json:"round"`
	Table      int        `json:"table"`
	Game       GameRecord `json:"game"`
}

// TournamentRecord is a tournament as it is kept
type TournamentRecord struct {
	Code     ID                  `json:"code"`
	Created  time.Time           `json:"created"`
	Snapshot tournament.Snapshot `json:"snapshot"`
	// Whether it has an image. The archive tells it, and does not keep it
	HasImage bool `json:"-"`
}

func (g *Game) record() GameRecord {
	r := GameRecord{
		Config:    g.config,
		Seats:     make(map[int]SavedSeat),
		State:     g.state,
		Moves:     append(make([]string, 0, len(g.moves)), g.moves...),
		Running:   g.running,
		Fixed:     g.fixed,
		Forfeited: g.forfeited,
		Condition: g.condition,
	}

	for player, seat := range g.seats {
		r.Seats[player] = SavedSeat{User: seat.UserID, Name: seat.Name, Color: seat.Color, Ready: seat.Ready}
	}

	if g.clocks != nil {
		r.Clocks = map[int]int64{1: g.clocks[1].Milliseconds(), 2: g.clocks[2].Milliseconds()}
	}

	return r
}

// Brings back a game from its record by playing its moves again. The time
// of the clock that was running counts again from now: a restart gives back
// to the player the time since the last move. The players of a game of a
// tournament that had not started have the whole time to get ready again.
// A rematch that was offered is not: a restart ends it
func restoreGame(r GameRecord, ready time.Duration) (*Game, error) {
	g := NewGame()
	g.config = r.Config
	g.fixed = r.Fixed

	for player, seat := range r.Seats {
		if player != 1 && player != 2 {
			return nil, fmt.Errorf("there is no seat %d", player)
		}

		g.seats[player] = Seat{UserID: seat.User, Name: seat.Name, Color: seat.Color, Ready: seat.Ready}
	}

	switch r.State {
	case NotStarted:
		if len(r.Moves) > 0 {
			return nil, fmt.Errorf("moves in a game that has not started")
		}

		if g.fixed {
			g.readyUntil = g.now().Add(ready)
		}

		return g, nil

	case Win1, Win2, BothLost:
		if r.Forfeited {
			g.state, g.forfeited, g.condition = r.State, true, r.Condition
			return g, nil
		}

	case Turn1, Turn2, Draw:
	default:
		return nil, fmt.Errorf("unknown state %q", r.State)
	}

	g.start()

	for i, move := range r.Moves {
		player := 1 + i%2
		var err error

		if i < 2 {
			err = g.board.PlayOpening(player, move)
		} else {
			err = g.board.Play(player, move)
		}

		if err != nil {
			return nil, fmt.Errorf("move %d, %s: %w", i+1, move, err)
		}

		g.moves = append(g.moves, move)
	}

	g.state, g.turn, g.condition = r.State, len(r.Moves)+1, r.Condition

	if (r.State == Turn1) != (len(r.Moves)%2 == 0) && (r.State == Turn1 || r.State == Turn2) {
		return nil, fmt.Errorf("%s after %d moves", r.State, len(r.Moves))
	}

	// A game lost on time, or given up, ends on the turn that was not played
	if g.Finished() && r.Condition != cirya.Time && r.Condition != cirya.Resign {
		g.turn = len(r.Moves)
	}

	g.clocks, g.running = nil, 0

	if r.Clocks != nil {
		g.clocks = map[int]time.Duration{
			1: time.Duration(r.Clocks[1]) * time.Millisecond,
			2: time.Duration(r.Clocks[2]) * time.Millisecond,
		}

		if !g.Finished() {
			g.running, g.since = r.Running, g.now()
		}
	}

	return g, nil
}
