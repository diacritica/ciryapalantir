package app

import (
	"testing"
	"time"

	"cirya.me/server/internal/tournament"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// A game of a tournament for alice (white) and bob (black), with a clock the
// test moves on
func fixedGame() (*Game, *fakeTime) {
	clock := &fakeTime{now: time.Date(2026, 12, 1, 18, 0, 0, 0, time.UTC)}
	g := NewFixedGame(GameConfig{Size: 5, Clock: 300}, Seat{UserID: "alice", Name: "Alice"}, Seat{UserID: "bob", Name: "Bob"}, time.Minute)
	g.now = func() time.Time { return clock.now }
	g.readyUntil = clock.now.Add(time.Minute)
	return g, clock
}

func TestTheTimeToGetReady(t *testing.T) {
	g, clock := fixedGame()

	left, waiting := g.ReadyLeft()
	assert.True(t, waiting)
	assert.Equal(t, time.Minute, left)
	assert.Equal(t, int64(60000), *g.Status().ReadyLeft)

	clock.pass(40 * time.Second)
	assert.False(t, g.ExpireReady(), "there are twenty seconds left")
	assert.Equal(t, int64(20000), *g.Status().ReadyLeft)

	g.SetReady("alice", 1, true)
	g.SetReady("bob", 2, true)
	_, waiting = g.ReadyLeft()
	assert.False(t, waiting, "the game has started")
	assert.Nil(t, g.Status().ReadyLeft)

	clock.pass(time.Hour)
	assert.False(t, g.ExpireReady(), "a game that started is never a forfeit")
	assert.Equal(t, Turn1, g.State())
}

func TestWhoIsReadyWins(t *testing.T) {
	for _, c := range []struct {
		ready []int
		state GameState
	}{
		{[]int{1}, Win1}, {[]int{2}, Win2}, {nil, BothLost},
	} {
		g, clock := fixedGame()

		for _, player := range c.ready {
			_, err := g.SetReady([]ID{"", "alice", "bob"}[player], player, true)
			require.NoError(t, err)
		}

		clock.pass(time.Minute)
		require.True(t, g.ExpireReady())
		assert.Equal(t, c.state, g.State())
		assert.True(t, g.Finished())
		assert.True(t, g.Forfeited())
		assert.Nil(t, g.Status().Rematch, "no rematch in a tournament")

		_, err := g.SetReady("alice", 1, true)
		assert.ErrorIs(t, err, refusal{CodeGameFinished, "the time to get ready is over"})
	}
}

// Getting ready and then not counts as not ready
func TestReadyAndThenNot(t *testing.T) {
	g, clock := fixedGame()
	g.SetReady("alice", 1, true)
	g.SetReady("alice", 1, false)
	g.SetReady("bob", 2, true)

	clock.pass(time.Minute)
	require.True(t, g.ExpireReady())
	assert.Equal(t, Win2, g.State())
}

// A normal game has no time to get ready
func TestOnlyTournamentGamesWait(t *testing.T) {
	g := NewGame()
	_, waiting := g.ReadyLeft()
	assert.False(t, waiting)
	assert.False(t, g.ExpireReady())
	assert.Nil(t, g.Status().ReadyLeft)
}

// With the rooms and the tournament: the room ends the game on its own when
// the time runs out, tells the players, and the tournament counts it
func TestATournamentGameNobodyPlays(t *testing.T) {
	store := NewStore()
	store.readyTime = 100 * time.Millisecond
	tr, err := store.CreateTournament("organizer", tournamentConfig())
	require.NoError(t, err)
	organizer, _ := connectTo(t, tr, "organizer")

	for _, user := range []ID{"alice", "bob", "carol", "dave"} {
		c, _ := connectTo(t, tr, user)
		tr.Receive(c, tparse(t, JoinTournament, Params{"name": string(user)}))
		expect(t, c, EntrantJoined)
	}

	tr.Receive(organizer, tparse(t, StartTournament, nil))
	games := viewOf(t, expect(t, organizer, RoundStarted)).Rounds[0].Games
	require.Len(t, games, 2)

	// In the first game only white gets ready; in the second, nobody
	first, _ := store.Room(ID(games[0].Room))
	_, white, _ := tr.t.Player(games[0].White)
	w := NewClient(ID(white))
	first.Join(w)
	status := expect(t, w, StatusResponse)["status"].(map[string]any)
	assert.Greater(t, status["readyLeft"].(float64), 0.0, "the countdown is in the status")
	first.Receive(w, parse(t, SetReady, Params{"player": 1, "ready": true}))

	finished := expect(t, w, GameFinished)["params"].(map[string]any)
	assert.Equal(t, "WIN_1", finished["result"])
	assert.Equal(t, "FORFEIT", finished["winCondition"])

	results := map[float64]map[string]any{}

	for len(results) < 2 {
		params := expect(t, organizer, GameResult)["params"].(map[string]any)
		results[params["table"].(float64)] = params
	}

	assert.Equal(t, "WHITE", results[1]["result"])
	assert.Equal(t, true, results[1]["forfeit"])
	assert.Equal(t, "NOBODY", results[2]["result"])

	view := viewOf(t, expect(t, organizer, RoundStarted))
	assert.Len(t, view.Rounds, 2, "the next round starts")

	for _, s := range view.Standings {
		if s.ID == games[0].White {
			assert.Equal(t, 2.0, s.Points, "a win by forfeit is a win, 2 points in a Swiss round")
		} else {
			assert.Zero(t, s.Points)
		}
	}

	assert.Equal(t, tournament.Nobody, view.Rounds[0].Games[1].Result)
}
