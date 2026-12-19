package app

import (
	"testing"
	"time"

	"cirya.me/server/internal/cirya"
	"cirya.me/server/internal/tournament"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestAPlayerResigns(t *testing.T) {
	g, clock := clockGame(t)
	play(t, g, "alice", 1, "c3")
	play(t, g, "bob", 2, "c2")
	play(t, g, "alice", 1, "b3")
	clock.pass(20 * time.Second)

	// Black gives up while it is black's turn: the clock stops where it was
	turn, condition, err := g.Resign("bob", 2)
	require.NoError(t, err)
	assert.Equal(t, 4, turn, "the turn that was being played")
	assert.Equal(t, cirya.Resign, condition)
	assert.Equal(t, Win1, g.State())
	white, black, running := clocksOf(g)
	assert.Equal(t, 0, running)
	clock.pass(time.Minute)
	white2, black2, _ := clocksOf(g)
	assert.Equal(t, white, white2)
	assert.Equal(t, black, black2, "no clock runs once it is over")
	assert.NotNil(t, g.Status().Rematch, "a rematch is offered as after any game")

	_, _, err = g.Resign("alice", 1)
	assertRefused(t, CodeGameFinished, err)
}

// Whose turn it is does not matter, nor whether there is a clock
func TestResigningOutOfTurnWithoutClock(t *testing.T) {
	g := startedGame(t)
	g.config.Clock = 0
	g.clocks = nil
	play(t, g, "alice", 1, "c3")

	_, _, err := g.Resign("bob", 1)
	assertRefused(t, CodeNotYourSeat, err)

	turn, condition, err := g.Resign("alice", 1)
	require.NoError(t, err)
	assert.Equal(t, 2, turn)
	assert.Equal(t, cirya.Resign, condition)
	assert.Equal(t, Win2, g.State())
}

func TestResigningBeforeTheGameIsNot(t *testing.T) {
	g := NewGame()
	g.Sit("alice", 1, "Alice", "white")
	_, _, err := g.Resign("alice", 1)
	assertRefused(t, CodeGameNotStarted, err)
}

// A player whose time ran out before the resignation came lost on time
func TestResigningTooLate(t *testing.T) {
	g, clock := clockGame(t)
	play(t, g, "alice", 1, "c3")
	play(t, g, "bob", 2, "c2")
	clock.pass(6 * time.Minute)

	_, condition, err := g.Resign("alice", 1)
	require.NoError(t, err)
	assert.Equal(t, cirya.Time, condition)
	assert.Equal(t, Win2, g.State())
}

func TestAResignedGameComesBack(t *testing.T) {
	g, _ := clockGame(t)
	play(t, g, "alice", 1, "c3")
	play(t, g, "bob", 2, "c2")
	g.Resign("alice", 1)

	restored := keep(t, g)
	assert.Equal(t, Win2, restored.State())
	assert.Equal(t, cirya.Resign, restored.condition)
	assert.Equal(t, g.Status().Turn, restored.Status().Turn)
}

// In a tournament, resigning is losing the game, played and not forfeited
func TestResigningInATournament(t *testing.T) {
	store, tr := newTournamentRoomForTest(t)
	organizer, _ := connectTo(t, tr, "organizer")

	for _, user := range []ID{"alice", "bob", "carol", "dave"} {
		c, _ := connectTo(t, tr, user)
		tr.Receive(c, tparse(t, JoinTournament, Params{"name": string(user)}))
		expect(t, c, EntrantJoined)
	}

	tr.Receive(organizer, tparse(t, StartTournament, nil))
	g := viewOf(t, expect(t, organizer, RoundStarted)).Rounds[0].Games[0]
	room, _ := store.Room(ID(g.Room))
	_, white, _ := tr.t.Player(g.White)
	_, black, _ := tr.t.Player(g.Black)
	w, b := NewClient(ID(white)), NewClient(ID(black))
	room.Join(w)
	room.Join(b)
	room.Receive(w, parse(t, SetReady, Params{"player": 1, "ready": true}))
	room.Receive(b, parse(t, SetReady, Params{"player": 2, "ready": true}))
	expect(t, w, StartGame)

	room.Receive(w, parse(t, Resign, Params{"player": 1}))
	finished := expect(t, b, GameFinished)["params"].(map[string]any)
	assert.Equal(t, "WIN_2", finished["result"])
	assert.Equal(t, "RESIGN", finished["winCondition"])

	result := expect(t, organizer, GameResult)["params"].(map[string]any)
	assert.Equal(t, "BLACK", result["result"])
	assert.Equal(t, false, result["forfeit"], "it was played: a plain defeat")
	assert.Equal(t, tournament.BlackWins, statusOf(t, tr, organizer).Rounds[0].Games[0].Result)
}
