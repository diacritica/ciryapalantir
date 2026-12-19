package api_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"cirya.me/server/api"
	"cirya.me/server/internal/app"
	"cirya.me/server/internal/archive"
	"cirya.me/server/internal/bot"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// A server that keeps everything in the SQLite file
type keptServer struct {
	*httptest.Server
	store   *app.Store
	archive *archive.SQLite
}

func openServer(t *testing.T, path string) *keptServer {
	t.Helper()
	kept, err := archive.Open(path)
	require.NoError(t, err)
	store, err := app.OpenStore(kept)
	require.NoError(t, err)

	return &keptServer{Server: httptest.NewServer(api.New(store)), store: store, archive: kept}
}

// The server stops as a restart would stop it
func (s *keptServer) stop() {
	s.store.Stop()
	s.Close()
	s.archive.Close()
}

func request(t *testing.T, s *httptest.Server, method, path, user string, body []byte) (int, []byte) {
	t.Helper()
	req, _ := http.NewRequest(method, s.URL+path, bytes.NewReader(body))

	if user != "" {
		req.Header.Set("Cookie", "cirya-user="+user)
	}

	res, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	defer res.Body.Close()

	var answer bytes.Buffer
	answer.ReadFrom(res.Body)
	return res.StatusCode, answer.Bytes()
}

func picture(t *testing.T, width, height int) []byte {
	img := image.NewRGBA(image.Rect(0, 0, width, height))
	img.Set(3, 4, color.RGBA{200, 120, 40, 255})
	var out bytes.Buffer
	require.NoError(t, png.Encode(&out, img))
	return out.Bytes()
}

// The games of the tournament as the archive gives them, by room
func archivedGames(t *testing.T, s *httptest.Server, code string) (map[string]any, map[string]app.GameArchive) {
	t.Helper()
	status, body := request(t, s, http.MethodGet, "/archive/tournaments/"+code, "", nil)
	require.Equal(t, http.StatusOK, status, string(body))

	var tournament map[string]any
	require.NoError(t, json.Unmarshal(body, &tournament))
	var games struct{ Games []app.GameArchive }
	require.NoError(t, json.Unmarshal(body, &games))
	byRoom := make(map[string]app.GameArchive)

	for _, g := range games.Games {
		byRoom[string(g.Code)] = g
	}

	return tournament, byRoom
}

// The server stops in the middle of the second round of a tournament, and
// comes back with it: the games go on where they were, the bots come back
// to them, and the tournament ends as any other. Then it can be seen again,
// with every move of every game
func TestATournamentSurvivesARestart(t *testing.T) {
	path := filepath.Join(t.TempDir(), "cirya.db")
	first := openServer(t, path)
	o, code := organize(t, first.Server)
	o.send("ChangeFormat", map[string]any{"system": "SWISS", "maxPlayers": 8})
	o.until(func(tm map[string]any) bool { return tm["format"].(map[string]any)["system"] == "SWISS" })

	status, _ := request(t, first.Server, http.MethodPut, "/tournaments/"+code+"/image", "someone", picture(t, 600, 400))
	assert.Equal(t, http.StatusForbidden, status, "only the organizer")
	status, _ = request(t, first.Server, http.MethodPut, "/tournaments/"+code+"/image", "organizer", []byte("not an image"))
	assert.Equal(t, http.StatusBadRequest, status)
	status, _ = request(t, first.Server, http.MethodPut, "/tournaments/"+code+"/image", "organizer", picture(t, 1025, 10))
	assert.Equal(t, http.StatusBadRequest, status, "too large")
	status, body := request(t, first.Server, http.MethodPut, "/tournaments/"+code+"/image", "organizer", picture(t, 600, 400))
	require.Equal(t, http.StatusNoContent, status, string(body))

	// Six bots that think a little before each move, so that the games
	// of the second round are halfway when the server stops
	const bots = 6
	options := func(i int) bot.Options {
		return bot.Options{Name: fmt.Sprintf("bot %d", i+1), Delay: 30 * time.Millisecond}
	}
	users := make([]string, bots)
	ctx, cancel := context.WithTimeout(context.Background(), tournamentTimeout)
	defer cancel()
	var wg sync.WaitGroup

	for i := range users {
		user, err := bot.NewUser(ctx, bot.Server(first.URL))
		require.NoError(t, err)
		users[i] = user
		wg.Add(1)

		go func() {
			defer wg.Done()
			bot.PlayTournament(ctx, bot.Server(first.URL), user, code, options(i))
		}()
	}

	o.until(func(tm map[string]any) bool { return entrants(tm) == bots })
	o.send("StartTournament", nil)
	o.until(func(tm map[string]any) bool { return len(tm["rounds"].([]any)) == 2 })
	time.Sleep(200 * time.Millisecond)

	first.stop()
	cancel()
	wg.Wait()

	// What the archive had when the server stopped
	kept, err := archive.Open(path)
	require.NoError(t, err)
	tournaments, rooms, err := kept.Open()
	require.NoError(t, err)
	kept.Close()
	require.Len(t, tournaments, 1)
	before := make(map[app.ID][]string)
	halfway := 0

	for _, r := range rooms {
		before[r.Code] = r.Game.Moves

		if r.Round == 2 && len(r.Game.Moves) > 0 && (r.Game.State == app.Turn1 || r.Game.State == app.Turn2) {
			halfway++
		}
	}

	require.Positive(t, halfway, "a game of the second round was being played")

	// The server comes back, and so do the organizer and the bots
	second := openServer(t, path)
	t.Cleanup(second.stop)
	o = follow(t, second.Server, code)
	ctx, cancel = context.WithTimeout(context.Background(), tournamentTimeout)
	defer cancel()
	champions := make([]int, bots)

	for i, user := range users {
		wg.Add(1)

		go func() {
			defer wg.Done()
			champion, err := bot.PlayTournament(ctx, bot.Server(second.URL), user, code, options(i))
			assert.NoError(t, err, "bot %d", i+1)
			champions[i] = champion
		}()
	}

	final := o.until(func(tm map[string]any) bool { return tm["state"] == "FINISHED" })
	wg.Wait()
	checkTheEnd(t, second.Server, final, champions)
	assert.Len(t, final["rounds"], 3)

	// Every game can be seen again, and those that were halfway went on
	// from where they were
	tournament, games := archivedGames(t, second.Server, code)
	assert.Equal(t, "FINISHED", tournament["state"])
	assert.Equal(t, true, tournament["image"])
	assert.Len(t, games, 3*bots/2+1, "the games of the three rounds and the final")

	for room, moves := range before {
		g, ok := games[string(room)]
		require.True(t, ok, "room %s", room)
		require.GreaterOrEqual(t, len(g.Moves), len(moves), "room %s", room)
		assert.Equal(t, moves, g.Moves[:len(moves)], "room %s", room)
	}

	for room, g := range games {
		assert.NotEmpty(t, g.Moves, "room %s", room)
		assert.Contains(t, []app.GameState{app.Win1, app.Win2, app.Draw}, g.State, "room %s", room)
		assert.Empty(t, g.Players[1].UserID, "the users stay in the server")
	}

	status, body = request(t, second.Server, http.MethodGet, "/archive/games/"+string(final["final"].(map[string]any)["room"].(string)), "", nil)
	require.Equal(t, http.StatusOK, status)
	assert.NotContains(t, string(body), users[0], "the users stay in the server")

	status, body = request(t, second.Server, http.MethodGet, "/tournaments/"+code+"/image", "", nil)
	require.Equal(t, http.StatusOK, status)
	img, format, err := image.Decode(bytes.NewReader(body))
	require.NoError(t, err)
	assert.Equal(t, "png", format)
	assert.Equal(t, image.Pt(600, 400), img.Bounds().Size())

	status, body = request(t, second.Server, http.MethodGet, "/archive/tournaments", "", nil)
	require.Equal(t, http.StatusOK, status)
	var list []app.TournamentEntry
	require.NoError(t, json.Unmarshal(body, &list))
	require.Len(t, list, 1)
	assert.Equal(t, app.ID(code), list[0].Code)
	assert.Equal(t, bots, list[0].Players)
	assert.Equal(t, fmt.Sprintf("bot %d", champions[0]), list[0].Champion)
	assert.True(t, list[0].Image)
}

// A room that ends for lack of clients does not come back, but its game
// can still be seen
func TestAnEndedRoomStaysInTheArchive(t *testing.T) {
	path := filepath.Join(t.TempDir(), "cirya.db")
	first := openServer(t, path)
	room := newRoom(t, first.Server)
	empty := newRoom(t, first.Server)

	alice := connect(t, first.Server, room, "alice")
	alice.send("JoinGame", map[string]any{"player": 1, "color": "white", "name": "Alice"})
	alice.expect("PlayerJoined")
	alice.conn.Close()

	ended := 0
	require.Eventually(t, func() bool { ended += first.store.EndIdleRooms(0); return ended == 2 }, 5*time.Second, 10*time.Millisecond)
	first.stop()

	second := openServer(t, path)
	t.Cleanup(second.stop)
	_, found := second.store.Room(app.ID(room))
	assert.False(t, found, "it ended")

	status, body := request(t, second.Server, http.MethodGet, "/archive/games/"+room, "", nil)
	require.Equal(t, http.StatusOK, status)
	var g app.GameArchive
	require.NoError(t, json.Unmarshal(body, &g))
	assert.Equal(t, "Alice", g.Players[1].Name)
	assert.Equal(t, app.NotStarted, g.State)

	status, _ = request(t, second.Server, http.MethodGet, "/archive/games/"+empty, "", nil)
	assert.Equal(t, http.StatusNotFound, status, "a room nobody sat in is not kept")
}

// Without archive the server says it keeps nothing
func TestAServerThatKeepsNothing(t *testing.T) {
	s := newServer(t)

	for _, path := range []string{"/archive/tournaments", "/archive/tournaments/AAAAAA", "/archive/games/AAAAAA", "/tournaments/AAAAAA/image"} {
		status, _ := request(t, s, http.MethodGet, path, "", nil)
		assert.Equal(t, http.StatusNotFound, status, path)
	}
}
