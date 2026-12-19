package bot

import (
	"context"
	"errors"
	"fmt"
	"sync"
)

// The tournament as the server shows it to the bot, with what the bot needs
type tournament struct {
	State  string `json:"state"`
	Me     int    `json:"me"`
	Rounds []struct {
		Games []game `json:"games"`
	} `json:"rounds"`
	Final    *game `json:"final"`
	Champion int   `json:"champion"`
}

type game struct {
	White  int    `json:"white"`
	Black  int    `json:"black"`
	Result string `json:"result"`
	Room   string `json:"room"`
}

// Its games that are being played
func (t *tournament) mine() []game {
	var games []game

	for _, r := range t.Rounds {
		games = append(games, r.Games...)
	}

	if t.Final != nil {
		games = append(games, *t.Final)
	}

	var mine []game

	for _, g := range games {
		if g.Result == "" && g.Room != "" && (g.White == t.Me || g.Black == t.Me) {
			mine = append(mine, g)
		}
	}

	return mine
}

// ErrNotPlaying is the end of a bot that is not in the tournament: it was
// full, it was removed or the tournament started without it
var ErrNotPlaying = errors.New("the bot is not playing the tournament")

// PlayTournament enters the tournament with the user and plays each game it
// gets, until the tournament is over. It tells the id of the champion
func PlayTournament(ctx context.Context, server, user, code string, options Options) (champion int, err error) {
	ctx, cancel := context.WithCancelCause(ctx)
	defer cancel(nil)

	conn, err := dial(ctx, server, user, "/tournaments/"+code)

	if err != nil {
		return 0, err
	}

	defer conn.Close()

	if err := conn.send(message{Type: "JoinTournament", Params: map[string]any{"name": options.Name}}); err != nil {
		return 0, err
	}

	// Its games stop with it, and it waits for them
	var games sync.WaitGroup
	defer func() {
		cancel(nil)
		games.Wait()
	}()

	playing := make(map[string]bool)
	joined := false

	for {
		m, err := conn.read(ctx)

		if err != nil {
			// A game that failed has cancelled the context with its error
			if cause := context.Cause(ctx); cause != nil {
				return 0, cause
			}

			return 0, err
		}

		if m.Type == "Error" && !joined {
			return 0, fmt.Errorf("%w: %v", ErrNotPlaying, m.Params["message"])
		}

		t := m.Tournament

		if t == nil {
			continue
		}

		joined = joined || t.Me != 0

		switch {
		case t.State == "FINISHED":
			return t.Champion, nil
		case joined && t.Me == 0, t.State != "LOBBY" && t.Me == 0:
			return 0, ErrNotPlaying
		}

		for _, g := range t.mine() {
			if playing[g.Room] {
				continue
			}

			playing[g.Room] = true
			seat := 1

			if g.Black == t.Me {
				seat = 2
			}

			games.Add(1)

			go func(room string) {
				defer games.Done()

				if err := PlayGame(ctx, server, user, room, seat, options); err != nil && ctx.Err() == nil {
					cancel(fmt.Errorf("room %s: %w", room, err))
				}
			}(g.Room)
		}
	}
}
