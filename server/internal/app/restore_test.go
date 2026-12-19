package app

import (
	"encoding/json"
	"slices"
	"sync"
	"testing"
	"time"

	"cirya.me/server/internal/tournament"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// An archive in memory that keeps the records as JSON, as SQLite does
type memArchive struct {
	mu          sync.Mutex
	rooms       map[ID][]byte
	tournaments map[ID][]byte
	closed      map[ID]bool
	images      map[ID][]byte
}

func newMemArchive() *memArchive {
	return &memArchive{rooms: map[ID][]byte{}, tournaments: map[ID][]byte{}, closed: map[ID]bool{}, images: map[ID][]byte{}}
}

func (m *memArchive) SaveRoom(r RoomRecord) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.rooms[r.Code], _ = json.Marshal(r)
	return nil
}

func (m *memArchive) CloseRoom(code ID) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.closed[code] = true
	return nil
}

func (m *memArchive) SaveTournament(r TournamentRecord) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.tournaments[r.Code], _ = json.Marshal(r)
	return nil
}

func (m *memArchive) CloseTournament(code ID) error { return m.CloseRoom(code) }

func (m *memArchive) RoomCodeTaken(code ID) (bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	_, taken := m.rooms[code]
	return taken, nil
}

func (m *memArchive) TournamentCodeTaken(code ID) (bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	_, taken := m.tournaments[code]
	return taken, nil
}

func (m *memArchive) Open() ([]TournamentRecord, []RoomRecord, error) {
	tournaments, _ := m.Tournaments()
	rooms := m.room(func(RoomRecord) bool { return true })
	tournaments = slices.DeleteFunc(tournaments, func(r TournamentRecord) bool { return m.isClosed(r.Code) })
	rooms = slices.DeleteFunc(rooms, func(r RoomRecord) bool { return m.isClosed(r.Code) })
	return tournaments, rooms, nil
}

func (m *memArchive) isClosed(code ID) bool {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.closed[code]
}

func (m *memArchive) Tournaments() ([]TournamentRecord, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	var all []TournamentRecord

	for code, data := range m.tournaments {
		var r TournamentRecord
		json.Unmarshal(data, &r)
		r.HasImage = m.images[code] != nil
		all = append(all, r)
	}

	return all, nil
}

func (m *memArchive) Tournament(code ID) (TournamentRecord, bool, error) {
	all, _ := m.Tournaments()

	for _, r := range all {
		if r.Code == code {
			return r, true, nil
		}
	}

	return TournamentRecord{}, false, nil
}

func (m *memArchive) room(keep func(RoomRecord) bool) []RoomRecord {
	m.mu.Lock()
	defer m.mu.Unlock()
	var found []RoomRecord

	for _, data := range m.rooms {
		var r RoomRecord
		json.Unmarshal(data, &r)

		if keep(r) {
			found = append(found, r)
		}
	}

	return found
}

func (m *memArchive) TournamentRooms(code ID) ([]RoomRecord, error) {
	return m.room(func(r RoomRecord) bool { return r.Tournament == code }), nil
}

func (m *memArchive) Room(code ID) (RoomRecord, bool, error) {
	found := m.room(func(r RoomRecord) bool { return r.Code == code })

	if len(found) == 0 {
		return RoomRecord{}, false, nil
	}

	return found[0], true, nil
}

func (m *memArchive) SaveImage(code ID, png []byte) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.images[code] = png
	return nil
}

func (m *memArchive) Image(code ID) ([]byte, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.images[code], nil
}

// Changes what the archive has of a room
func (m *memArchive) change(t *testing.T, code ID, change func(*RoomRecord)) {
	m.mu.Lock()
	defer m.mu.Unlock()
	var r RoomRecord
	require.NoError(t, json.Unmarshal(m.rooms[code], &r))
	change(&r)
	m.rooms[code], _ = json.Marshal(r)
}

// The server stops at the worst moments: the room of the first game kept
// how it ended, but the tournament never heard it; the room of the second
// game never got to keep itself. Both come back as they should
func TestTheWorstMomentToStop(t *testing.T) {
	archive := newMemArchive()
	first, err := openStore(archive, time.Hour)
	require.NoError(t, err)
	tr, err := first.CreateTournament("organizer", tournamentConfig())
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
	code := tr.Code()

	// Both rooms keep themselves when they start
	require.Eventually(t, func() bool { return len(archive.room(func(RoomRecord) bool { return true })) == 2 }, time.Second, time.Millisecond)
	first.Stop()

	archive.change(t, ID(games[0].Room), func(r *RoomRecord) {
		r.Game.State, r.Game.Forfeited, r.Game.Condition = Win1, true, "FORFEIT"
	})
	archive.mu.Lock()
	delete(archive.rooms, ID(games[1].Room))
	archive.mu.Unlock()

	second, err := openStore(archive, 100*time.Millisecond)
	require.NoError(t, err)
	defer second.Stop()

	tr, ok := second.Tournament(code)
	require.True(t, ok)
	remade, ok := second.Room(ID(games[1].Room))
	require.True(t, ok, "the room of the second game is made again")
	assert.True(t, remade.game.fixed)

	organizer, _ = connectTo(t, tr, "organizer")
	var view TournamentView
	require.Eventually(t, func() bool {
		view = statusOf(t, tr, organizer)
		return len(view.Rounds) == 2
	}, 5*time.Second, 10*time.Millisecond, "the tournament goes on")

	played := view.Rounds[0].Games
	assert.Equal(t, tournament.WhiteWins, played[0].Result, "the first game tells how it ended")
	assert.True(t, played[0].Forfeit)
	assert.Equal(t, tournament.Nobody, played[1].Result, "nobody came to the second game")
}

// A record that cannot come back does not stop the others
func TestABrokenRecordStaysOut(t *testing.T) {
	archive := newMemArchive()
	archive.SaveRoom(RoomRecord{Code: "GOOD", Game: GameRecord{State: NotStarted, Config: GameConfig{Size: 5}, Seats: map[int]SavedSeat{1: {User: "alice"}}}})
	archive.SaveRoom(RoomRecord{Code: "BAD", Game: GameRecord{State: "PLAYING"}})

	store, err := openStore(archive, time.Minute)
	require.NoError(t, err)
	defer store.Stop()

	_, good := store.Room("GOOD")
	_, bad := store.Room("BAD")
	assert.True(t, good)
	assert.False(t, bad)
}
