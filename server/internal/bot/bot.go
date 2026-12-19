// Package bot plays Cirya against the server through its protocol, as the
// game does: a player for trying the game alone, for scripted games and for
// filling tournaments. On every turn of its seat it places a flat cirya on
// the first empty square, which is always legal.
//
// The server is given as host:port. Everything stops when the context ends.
package bot

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/gorilla/websocket"
)

// Options say how the bot plays a game
type Options struct {
	// The name the others see
	Name string
	// Turns to play first, in order, for scripted games
	Moves []string
	// Time to think before every turn
	Delay time.Duration
	// Accept a rematch when the game ends, once, and play the new game in
	// the other seat
	Rematch bool
	// Where to tell what the bot does; nothing when it is nil
	Logf func(format string, args ...any)
}

func (o Options) logf(format string, args ...any) {
	if o.Logf != nil {
		o.Logf(format, args...)
	}
}

type message struct {
	Type       string         `json:"type"`
	Params     map[string]any `json:"params,omitempty"`
	Status     *status        `json:"status,omitempty"`
	Tournament *tournament    `json:"tournament,omitempty"`
}

type status struct {
	Config struct {
		Size int `json:"size"`
	} `json:"config"`
	Board  map[string]map[string][]string `json:"board"`
	State  string                         `json:"state"`
	Turn   int                            `json:"turn"`
	Player int                            `json:"currentPlayer"`
}

// NewUser asks the server for a user, as the game does when it starts
func NewUser(ctx context.Context, server string) (string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodPut, "http://"+server+"/users", nil)

	if err != nil {
		return "", err
	}

	res, err := http.DefaultClient.Do(req)

	if err != nil {
		return "", err
	}

	defer res.Body.Close()

	var body struct{ ID string }
	err = json.NewDecoder(res.Body).Decode(&body)
	return body.ID, err
}

// A websocket of the user, closed when the context ends, which stops a read
// that is waiting
type connection struct {
	*websocket.Conn
	stop func() bool
}

func dial(ctx context.Context, server, user, path string) (*connection, error) {
	header := http.Header{"Cookie": {"cirya-user=" + user}}
	conn, _, err := websocket.DefaultDialer.DialContext(ctx, "ws://"+server+path, header)

	if err != nil {
		return nil, err
	}

	return &connection{Conn: conn, stop: context.AfterFunc(ctx, func() { conn.Close() })}, nil
}

func (c *connection) Close() error {
	c.stop()
	return c.Conn.Close()
}

func (c *connection) send(m message) error {
	return c.WriteJSON(m)
}

// Reads the next message. When the context has ended, that is the error
func (c *connection) read(ctx context.Context) (message, error) {
	var m message
	err := c.ReadJSON(&m)

	if ctx.Err() != nil {
		return m, ctx.Err()
	}

	return m, err
}

// PlayGame sits the user in the seat of the room, 1 (white) or 2 (black),
// and plays until the game is over and there is no rematch to play
func PlayGame(ctx context.Context, server, user, room string, seat int, options Options) error {
	conn, err := dial(ctx, server, user, "/rooms/"+room)

	if err != nil {
		return err
	}

	defer conn.Close()

	color := map[int]string{1: "white", 2: "black"}[seat]
	ready := []message{
		{Type: "JoinGame", Params: map[string]any{"player": seat, "color": color, "name": options.Name}},
		{Type: "SetReady", Params: map[string]any{"player": seat, "ready": true}},
	}

	for _, m := range ready {
		if err := conn.send(m); err != nil {
			return err
		}
	}

	options.logf("%s: sitting in seat %d of room %s", options.Name, seat, room)
	script, rematch := options.Moves, options.Rematch

	play := func(turn int, s status) error {
		move := firstEmpty(s)

		if len(script) > 0 {
			move, script = script[0], script[1:]
		}

		select {
		case <-time.After(options.Delay):
		case <-ctx.Done():
			return ctx.Err()
		}

		options.logf("%s: turn %d: %s", options.Name, turn, move)
		return conn.send(message{Type: "SubmitTurn", Params: map[string]any{"player": seat, "turn": turn, "move": move}})
	}

	for {
		m, err := conn.read(ctx)

		if err != nil {
			return err
		}

		switch m.Type {
		// The game as it is when the bot comes, which may be in its turn
		// when it comes back to a game that had started
		case "StatusResponse":
			s := m.Status

			switch {
			case s == nil:
			case s.Player == seat && (s.State == "TURN_1" || s.State == "TURN_2"):
				if err := play(s.Turn, *s); err != nil {
					return err
				}
			// It ended while the bot was away
			case s.State != "NOT_STARTED" && s.State != "TURN_1" && s.State != "TURN_2" && !rematch:
				return nil
			}

		case "StartGame", "Turn":
			if m.Params["rematch"] == true {
				seat, script = 3-seat, nil
				options.logf("%s: rematch, playing in seat %d", options.Name, seat)
			}

			next, _ := m.Params["nextPlayer"].(float64)
			turn, _ := m.Params["nextTurn"].(float64)

			if int(next) != seat || m.Status == nil {
				continue
			}

			if err := play(int(turn), *m.Status); err != nil {
				return err
			}

		case "InvalidTurn", "Error":
			options.logf("%s: %s: %v", options.Name, m.Type, m.Params)

		case "GameFinished":
			options.logf("%s: game over: %v", options.Name, m.Params)

			if !rematch {
				return nil
			}

			rematch = false

			if err := conn.send(message{Type: "Rematch", Params: map[string]any{"player": seat, "accept": true}}); err != nil {
				return err
			}

		case "RematchChanged":
			if state := m.Params["state"]; state != "OPEN" {
				options.logf("%s: no rematch: %v", options.Name, state)
				return nil
			}
		}
	}
}

// The first empty square, rank by rank from a1. The board is full when the
// game would already be over
func firstEmpty(s status) string {
	for rank := 1; rank <= s.Config.Size; rank++ {
		for file := 0; file < s.Config.Size; file++ {
			r, f := fmt.Sprint(rank), string(rune('a'+file))

			if len(s.Board[r][f]) == 0 {
				return f + r
			}
		}
	}

	return ""
}

// Server takes host:port out of a URL like http://127.0.0.1:3333
func Server(url string) string {
	return strings.TrimPrefix(strings.TrimPrefix(url, "http://"), "https://")
}
