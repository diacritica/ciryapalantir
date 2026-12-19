package app

import (
	"encoding/json"
	"testing"
	"time"

	"cirya.me/server/internal/cirya"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// The status without the rematch, which a restart ends
func withoutRematch(g *Game) GameStatus {
	status := g.Status()
	status.Rematch = nil
	return status
}

// Through JSON and back, as the server keeps it, with the same time as the
// game it comes from
func keep(t *testing.T, g *Game) *Game {
	t.Helper()
	data, err := json.Marshal(g.record())
	require.NoError(t, err)

	var r GameRecord
	require.NoError(t, json.Unmarshal(data, &r))

	restored, err := restoreGame(r, time.Minute)
	require.NoError(t, err)
	restored.now = g.now
	restored.since = g.since
	restored.readyUntil = g.readyUntil
	return restored
}

// A game kept and brought back after every move is the same game, and goes
// on the same
func TestAGameComesBackAsItWas(t *testing.T) {
	g, clock := clockGame(t)
	assert.Equal(t, g.Status(), keep(t, g).Status(), "just started")

	// White builds a Londë on the third rank while black fills the first
	for turn, move := range []string{"a1", "a3", "b3", "b1", "c3", "c1", "d3", "d1", "e3"} {
		player, user := 1+turn%2, []ID{"alice", "bob"}[turn%2]
		clock.pass(7 * time.Second)
		g = keep(t, g)

		_, err := g.Play(user, player, turn+1, move)
		require.NoError(t, err)
		assert.Equal(t, withoutRematch(g), keep(t, g).Status(), "after %s", move)
	}

	assert.Equal(t, Win1, g.State())
	assert.Equal(t, cirya.Londi, g.condition)
	assert.Equal(t, g.Status().Turn, keep(t, g).Status().Turn)
}

func TestAGameLostOnTimeComesBack(t *testing.T) {
	g, clock := clockGame(t)
	play(t, g, "alice", 1, "c3")
	play(t, g, "bob", 2, "c2")
	clock.pass(6 * time.Minute)
	_, over := g.Timeout()
	require.True(t, over)

	restored := keep(t, g)
	assert.Equal(t, g.Status().Turn, restored.Status().Turn, "the turn that was not played")
	assert.Equal(t, cirya.Time, restored.condition)
	assert.Equal(t, Win2, restored.State())
}

// The clock that was running counts again from the restart
func TestARestartGivesBackTheTime(t *testing.T) {
	g, clock := clockGame(t)
	play(t, g, "alice", 1, "c3")
	play(t, g, "bob", 2, "c2")
	clock.pass(time.Minute)

	data, _ := json.Marshal(g.record())
	var r GameRecord
	json.Unmarshal(data, &r)
	restored, err := restoreGame(r, time.Minute)
	require.NoError(t, err)
	restored.now = g.now
	restored.since = clock.now

	clock.pass(10 * time.Second)
	assert.Equal(t, int64(290000), restored.Status().Clocks[1], "only what passed after the restart")
}

func TestGamesBeforeTheyStartComeBack(t *testing.T) {
	g := NewGame()
	g.Sit("alice", 2, "Alice", "black")
	g.SetReady("alice", 2, true)
	assert.Equal(t, g.Status(), keep(t, g).Status())

	fixed, clock := fixedGame()
	fixed.SetReady("bob", 2, true)
	clock.pass(50 * time.Second)

	data, _ := json.Marshal(fixed.record())
	var r GameRecord
	json.Unmarshal(data, &r)
	restored, err := restoreGame(r, time.Minute)
	require.NoError(t, err)
	restored.now = fixed.now
	restored.readyUntil = clock.now.Add(time.Minute)

	left, waiting := restored.ReadyLeft()
	assert.True(t, waiting)
	assert.Equal(t, time.Minute, left, "the whole time again")
	assert.True(t, restored.seats[2].Ready, "bob is still ready")
	assert.True(t, restored.fixed)

	clock.pass(time.Minute)
	restored.ExpireReady()
	assert.Equal(t, Win2, restored.State())

	forfeited := keep(t, restored)
	assert.Equal(t, Win2, forfeited.State())
	assert.True(t, forfeited.Forfeited())
	assert.Equal(t, cirya.Forfeit, forfeited.condition)
	assert.Equal(t, restored.Status(), forfeited.Status())
}

func TestABrokenRecord(t *testing.T) {
	cases := map[string]GameRecord{
		"an unknown state":     {State: "PLAYING"},
		"an illegal move":      {State: Turn1, Moves: []string{"a1", "z9"}},
		"the wrong turn":       {State: Turn1, Moves: []string{"a1"}},
		"moves before a start": {State: NotStarted, Moves: []string{"a1"}},
		"a third seat":         {State: NotStarted, Seats: map[int]SavedSeat{3: {}}},
	}

	for name, r := range cases {
		r.Config = GameConfig{Size: 5}
		_, err := restoreGame(r, time.Minute)
		assert.Error(t, err, name)
	}
}
