package app

import (
	"encoding/json"
	"fmt"
	"sync"
	"testing"
	"time"

	"cirya.me/server/internal/tournament"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func tournamentConfig() tournament.Config {
	var c tournament.Config
	c.Name, c.Organizer = "Torneo de Invierno", "nauta"
	c.Clocks.Rounds, c.Clocks.Final = 300, 420
	return c
}

func newTournamentRoomForTest(t *testing.T) (*Store, *TournamentRoom) {
	s := NewStore()
	tr, err := s.CreateTournament("organizer", tournamentConfig())
	require.NoError(t, err)
	return s, tr
}

func tparse(t *testing.T, kind MessageType, params Params) *Message {
	data, _ := json.Marshal(map[string]any{"type": kind, "params": params})
	m, err := ParseTournamentMessage(data)
	require.NoError(t, err)
	return m
}

// The tournament of a message, as the client got it
func viewOf(t *testing.T, msg map[string]any) TournamentView {
	t.Helper()
	data, _ := json.Marshal(msg["tournament"])
	var view TournamentView
	require.NoError(t, json.Unmarshal(data, &view))
	return view
}

// Connects a client of the user and reads the status it gets
func connectTo(t *testing.T, tr *TournamentRoom, user ID) (*Client, TournamentView) {
	t.Helper()
	c := NewClient(user)
	require.True(t, tr.Join(c))
	return c, viewOf(t, expect(t, c, TournamentStatus))
}

// The status now, asked by the client after everything it sent before
func statusOf(t *testing.T, tr *TournamentRoom, c *Client) TournamentView {
	t.Helper()
	tr.Receive(c, tparse(t, GetStatus, nil))
	return viewOf(t, expect(t, c, TournamentStatus))
}

func TestTheLobbyOfATournament(t *testing.T) {
	_, tr := newTournamentRoomForTest(t)
	organizer, view := connectTo(t, tr, "organizer")
	assert.True(t, view.Organizer)
	assert.Equal(t, 0, view.Me, "who organizes does not play")
	assert.Equal(t, tournament.Lobby, view.State)
	assert.Equal(t, tr.Code(), view.Code)

	alice, _ := connectTo(t, tr, "alice")
	tr.Receive(alice, tparse(t, JoinTournament, Params{"name": "Alice"}))
	joined := expect(t, alice, EntrantJoined)
	assert.Equal(t, 1, viewOf(t, joined).Me)
	assert.False(t, viewOf(t, joined).Organizer)

	seen := viewOf(t, expect(t, organizer, EntrantJoined))
	assert.Equal(t, 0, seen.Me, "each client sees itself")
	assert.Equal(t, []tournament.Entrant{{ID: 1, Name: "Alice"}}, seen.Entrants)
	assert.Equal(t, []int{1}, seen.Online)

	tr.Receive(organizer, tparse(t, JoinTournament, Params{"name": "nauta"}))
	assert.Equal(t, string(tournament.CodeOrganizer), expect(t, organizer, Error)["params"].(map[string]any)["code"])

	tr.Receive(alice, tparse(t, StartTournament, nil))
	assert.Equal(t, string(tournament.CodeNotOrganizer), expect(t, alice, Error)["params"].(map[string]any)["code"])

	tr.Receive(organizer, tparse(t, ChangeFormat, Params{"system": "LEAGUE", "maxPlayers": 8}))
	format := viewOf(t, expect(t, alice, FormatChanged)).Format
	assert.Equal(t, tournament.League, format.System)
	assert.Equal(t, 8, format.MaxPlayers)

	tr.Receive(organizer, tparse(t, RemoveEntrant, Params{"id": 1}))
	left := expect(t, alice, EntrantLeft)
	assert.Equal(t, true, left["params"].(map[string]any)["removed"])
	assert.Equal(t, 0, viewOf(t, left).Me, "alice is out")

	tr.Leave(alice)
	drain(t, alice)
	assert.Empty(t, statusOf(t, tr, organizer).Online)
}

// Many users try to come in at once: as many as fit are in, each with its
// own number, and the others hear it is full
func TestManyJoinAtOnce(t *testing.T) {
	_, tr := newTournamentRoomForTest(t)
	const users = 64
	var wg sync.WaitGroup
	answers := make(chan MessageType, users)

	for i := 0; i < users; i++ {
		wg.Add(1)

		go func(user ID) {
			defer wg.Done()
			c := NewClient(user)
			tr.Join(c)
			tr.Receive(c, tparse(t, JoinTournament, Params{"name": string(user)}))

			// Its own answer: the EntrantJoined of its user, or an Error
			for data := range c.Send() {
				var msg map[string]any
				json.Unmarshal(data, &msg)

				switch msg["type"] {
				case string(Error):
					answers <- Error
					tr.Leave(c)
					return
				case string(EntrantJoined):
					if viewOf(t, msg).Me != 0 {
						answers <- EntrantJoined
						go func() {
							for range c.Send() {
							}
						}()
						return
					}
				}
			}
		}(ID(fmt.Sprintf("user%02d", i)))
	}

	wg.Wait()
	close(answers)
	count := map[MessageType]int{}

	for a := range answers {
		count[a]++
	}

	assert.Equal(t, 16, count[EntrantJoined])
	assert.Equal(t, users-16, count[Error])

	organizer, view := connectTo(t, tr, "organizer")
	require.Len(t, view.Entrants, 16)

	for i, e := range view.Entrants {
		assert.Equal(t, i+1, e.ID, "the numbers go one after the other")
	}

	tr.Receive(organizer, tparse(t, StartTournament, nil))
	started := viewOf(t, expect(t, organizer, RoundStarted))
	assert.Len(t, started.Rounds[0].Games, 8)
}

// A tournament of eight that is started while players come, go and are
// removed from many goroutines, and whose games end all at once. Run with
// -race, it checks nothing is touched from two goroutines
func TestATournamentUnderLoad(t *testing.T) {
	store, tr := newTournamentRoomForTest(t)
	organizer, _ := connectTo(t, tr, "organizer")
	tr.Receive(organizer, tparse(t, ChangeFormat, Params{"maxPlayers": 8}))
	var wg sync.WaitGroup

	for i := 0; i < 8; i++ {
		wg.Add(1)

		go func(user ID) {
			defer wg.Done()
			c := NewClient(user)
			tr.Join(c)
			go func() {
				for range c.Send() {
				}
			}()

			// Coming in and going away a few times, and in at the end
			for j := 0; j < 5; j++ {
				tr.Receive(c, tparse(t, JoinTournament, Params{"name": string(user)}))
				tr.Receive(c, tparse(t, LeaveTournament, nil))
			}

			tr.Receive(c, tparse(t, JoinTournament, Params{"name": string(user)}))
		}(ID(fmt.Sprintf("p%d", i)))
	}

	// The organizer removes someone who is not there, while they come
	for i := 0; i < 20; i++ {
		tr.Receive(organizer, tparse(t, RemoveEntrant, Params{"id": 1000 + i}))
	}

	wg.Wait()
	require.Eventually(t, func() bool { return len(statusOf(t, tr, organizer).Entrants) == 8 }, waitTimeout, 10*time.Millisecond)

	tr.Receive(organizer, tparse(t, StartTournament, nil))
	expect(t, organizer, RoundStarted)

	// Every round ends with all its games at once, told by many goroutines
	for {
		view := statusOf(t, tr, organizer)

		if view.State == tournament.Finished {
			break
		}

		games := view.Rounds[len(view.Rounds)-1].Games

		if view.State == tournament.Final {
			games = []*tournament.Game{view.Final}
		}

		for _, g := range games {
			wg.Add(1)

			go func(g tournament.Game) {
				defer wg.Done()
				_, ok := store.Room(ID(g.Room))
				assert.True(t, ok, "the game has a room")
				tr.report(gameResult{round: g.Round, table: g.Table, state: Win1})
				// A result told twice does not count twice
				tr.report(gameResult{round: g.Round, table: g.Table, state: Win2})
			}(*g)
		}

		wg.Wait()
		expect(t, organizer, GameResult)
	}

	view := statusOf(t, tr, organizer)
	require.NotNil(t, view.Final)
	assert.Equal(t, view.Final.White, view.Champion, "white won every game")
}

// The room of a game tells the tournament how it ended
func TestAGameTellsItsResult(t *testing.T) {
	store, tr := newTournamentRoomForTest(t)
	organizer, _ := connectTo(t, tr, "organizer")
	users := []ID{"alice", "bob", "carol", "dave"}

	for _, user := range users {
		c, _ := connectTo(t, tr, user)
		tr.Receive(c, tparse(t, JoinTournament, Params{"name": string(user)}))
		expect(t, c, EntrantJoined)
	}

	tr.Receive(organizer, tparse(t, StartTournament, nil))
	view := viewOf(t, expect(t, organizer, RoundStarted))
	g := view.Rounds[0].Games[0]
	room, ok := store.Room(ID(g.Room))
	require.True(t, ok)

	_, white, _ := tr.t.Player(g.White)
	_, black, _ := tr.t.Player(g.Black)
	w, b := NewClient(ID(white)), NewClient(ID(black))
	room.Join(w)
	room.Join(b)
	status := expect(t, w, StatusResponse)["status"].(map[string]any)
	assert.Equal(t, 300.0, status["config"].(map[string]any)["clock"].(float64), "the clock of the rounds")

	// The seats are theirs: nobody else sits, and the colours do not change
	other := NewClient("mallory")
	room.Join(other)
	room.Receive(other, parse(t, JoinGame, Params{"player": 1, "name": "mallory", "color": "white"}))
	assert.Equal(t, string(CodeSeatTaken), expect(t, other, Error)["params"].(map[string]any)["code"])
	room.Receive(w, parse(t, ChangeConfig, Params{"clock": 0}))
	assert.Equal(t, string(CodeTournamentGame), expect(t, w, Error)["params"].(map[string]any)["code"])

	room.Receive(w, parse(t, SetReady, Params{"player": 1, "ready": true}))
	room.Receive(b, parse(t, SetReady, Params{"player": 2, "ready": true}))
	expect(t, w, StartGame)

	// White builds a Londë on the third rank while black fills the first
	for turn, move := range []string{"a1", "a3", "b3", "b1", "c3", "c1", "d3", "d1", "e3"} {
		player, c := 1, w

		if turn%2 == 1 {
			player, c = 2, b
		}

		room.Receive(c, parse(t, SubmitTurn, Params{"player": player, "turn": turn + 1, "move": move}))
	}

	finished := expect(t, w, GameFinished)
	assert.Nil(t, finished["status"].(map[string]any)["rematch"], "no rematch in a tournament")

	result := expect(t, organizer, GameResult)["params"].(map[string]any)
	assert.Equal(t, "WHITE", result["result"])
	assert.Equal(t, tournament.WhiteWins, statusOf(t, tr, organizer).Rounds[0].Games[0].Result)
}

// A room that ends its game after its tournament has ended does not wait
func TestAResultAfterTheEnd(t *testing.T) {
	_, tr := newTournamentRoomForTest(t)
	require.True(t, tr.EndIfEmptySince(time.Now().Add(time.Hour)))

	done := make(chan struct{})

	go func() {
		tr.report(gameResult{round: 1, table: 1, state: Win1})
		close(done)
	}()

	select {
	case <-done:
	case <-time.After(waitTimeout):
		t.Fatal("the report waited for a tournament that has ended")
	}

	assert.False(t, tr.Join(NewClient("late")))
}

// A tournament ends once it has been without clients and without games
// ending for long enough
func TestIdleTournamentsEnd(t *testing.T) {
	s, tr := newTournamentRoomForTest(t)
	c, _ := connectTo(t, tr, "organizer")

	assert.Equal(t, 0, s.EndIdleRooms(0), "a client is following it")

	tr.Leave(c)
	drain(t, c)
	assert.Equal(t, 0, s.EndIdleRooms(time.Hour))
	assert.Equal(t, 1, s.EndIdleRooms(0))

	_, ok := s.Tournament(tr.Code())
	assert.False(t, ok)
}
