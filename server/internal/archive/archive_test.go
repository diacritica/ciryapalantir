package archive

import (
	"path/filepath"
	"sync"
	"testing"
	"time"

	"cirya.me/server/internal/app"
	"cirya.me/server/internal/tournament"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func open(t *testing.T) (*SQLite, string) {
	t.Helper()
	path := filepath.Join(t.TempDir(), "cirya.db")
	a, err := Open(path)
	require.NoError(t, err)
	t.Cleanup(func() { a.Close() })
	return a, path
}

func room(code, tournament app.ID, moves ...string) app.RoomRecord {
	return app.RoomRecord{
		Code: code, Tournament: tournament, Round: 1, Table: 2,
		Game: app.GameRecord{State: app.Turn1, Moves: moves, Seats: map[int]app.SavedSeat{1: {User: "alice", Name: "Alice"}}},
	}
}

func TestRoomsAreKept(t *testing.T) {
	a, path := open(t)

	require.NoError(t, a.SaveRoom(room("AAAA", "")))
	require.NoError(t, a.SaveRoom(room("AAAA", "", "a1", "e5")))
	require.NoError(t, a.SaveRoom(room("BBBB", "TTTT")))
	require.NoError(t, a.SaveRoom(room("CCCC", "TTTT")))
	require.NoError(t, a.CloseRoom("CCCC"))
	require.NoError(t, a.CloseRoom("NONE"), "closing what is not there does nothing")

	kept, ok, err := a.Room("AAAA")
	require.NoError(t, err)
	require.True(t, ok)
	assert.Equal(t, []string{"a1", "e5"}, kept.Game.Moves, "the last saved")
	assert.Equal(t, app.ID("alice"), kept.Game.Seats[1].User)

	_, ok, err = a.Room("NONE")
	assert.NoError(t, err)
	assert.False(t, ok)

	ofTournament, err := a.TournamentRooms("TTTT")
	require.NoError(t, err)
	assert.Len(t, ofTournament, 2, "closed or not")

	taken, err := a.RoomCodeTaken("CCCC")
	require.NoError(t, err)
	assert.True(t, taken, "a closed room keeps its code")
	taken, _ = a.RoomCodeTaken("DDDD")
	assert.False(t, taken)

	// Again from the file
	a.Close()
	a, err = Open(path)
	require.NoError(t, err)
	defer a.Close()

	_, rooms, err := a.Open()
	require.NoError(t, err)
	var codes []app.ID

	for _, r := range rooms {
		codes = append(codes, r.Code)
	}

	assert.ElementsMatch(t, []app.ID{"AAAA", "BBBB"}, codes, "only the open ones come back")
}

func lobby(t *testing.T, name string) tournament.Snapshot {
	t.Helper()
	config := tournament.Config{Name: name, Organizer: "Org"}
	config.Clocks.Rounds, config.Clocks.Final = 300, 600
	tt, err := tournament.New("organizer", config)
	require.NoError(t, err)
	tt.Join("p1", "Uno")
	return tt.Snapshot()
}

func TestTournamentsAreKept(t *testing.T) {
	a, _ := open(t)
	first := time.Now().Add(-time.Hour).Truncate(time.Millisecond)

	require.NoError(t, a.SaveTournament(app.TournamentRecord{Code: "OLD1", Created: first, Snapshot: lobby(t, "Old")}))
	require.NoError(t, a.SaveTournament(app.TournamentRecord{Code: "NEW1", Created: first.Add(time.Minute), Snapshot: lobby(t, "New")}))
	require.NoError(t, a.CloseTournament("OLD1"))
	require.NoError(t, a.SaveImage("NEW1", []byte("png")))
	require.NoError(t, a.SaveImage("NEW1", []byte("png again")))

	all, err := a.Tournaments()
	require.NoError(t, err)
	require.Len(t, all, 2)
	assert.Equal(t, app.ID("NEW1"), all[0].Code, "the last made first")
	assert.True(t, all[0].HasImage)
	assert.False(t, all[1].HasImage)
	assert.True(t, first.Equal(all[1].Created))
	assert.Equal(t, "Uno", all[0].Snapshot.Entrants[0].Name)
	assert.Equal(t, tournament.User("p1"), all[0].Snapshot.Entrants[0].User)

	open, _, err := a.Open()
	require.NoError(t, err)
	require.Len(t, open, 1)
	assert.Equal(t, app.ID("NEW1"), open[0].Code)

	png, err := a.Image("NEW1")
	require.NoError(t, err)
	assert.Equal(t, "png again", string(png))
	png, err = a.Image("OLD1")
	assert.NoError(t, err)
	assert.Nil(t, png)

	taken, _ := a.TournamentCodeTaken("OLD1")
	assert.True(t, taken)
	taken, _ = a.TournamentCodeTaken("NONE")
	assert.False(t, taken)
}

// The rooms and the tournaments keep themselves from their goroutines
func TestManyKeepAtOnce(t *testing.T) {
	a, _ := open(t)
	var wg sync.WaitGroup

	for i := range 16 {
		wg.Add(1)

		go func() {
			defer wg.Done()
			code := app.ID(rune('A' + i))

			for range 20 {
				assert.NoError(t, a.SaveRoom(room(code, "")))
				_, _, err := a.Room(code)
				assert.NoError(t, err)
			}
		}()
	}

	wg.Wait()
	_, rooms, err := a.Open()
	require.NoError(t, err)
	assert.Len(t, rooms, 16)
}

func TestANewerFile(t *testing.T) {
	a, path := open(t)
	_, err := a.db.Exec("PRAGMA user_version = 99")
	require.NoError(t, err)
	a.Close()

	_, err = Open(path)
	assert.ErrorContains(t, err, "newer than this server")
}
