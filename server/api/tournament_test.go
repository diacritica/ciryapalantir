package api_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"cirya.me/server/api"
	"cirya.me/server/internal/app"
	"cirya.me/server/internal/bot"
	"github.com/gorilla/websocket"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Whole tournaments against a real server: an organizer and bots, each
// with its own user and its own websockets, as the game will have them

const tournamentTimeout = 60 * time.Second

const tournamentBody = `{
	"name": "Torneo de Invierno",
	"organizer": "nauta",
	"clocks": {"rounds": 300, "final": 420},
	"hennethAnnun": {"rounds": false, "final": true}
}`

// Makes a tournament as the user, and tells the status code and the body
func createTournament(t *testing.T, s *httptest.Server, user, body string) (int, string) {
	req, _ := http.NewRequest(http.MethodPut, s.URL+"/tournaments", strings.NewReader(body))

	if user != "" {
		req.Header.Set("Cookie", "cirya-user="+user)
	}

	res, err := http.DefaultClient.Do(req)
	require.NoError(t, err)
	defer res.Body.Close()

	var answer bytes.Buffer
	answer.ReadFrom(res.Body)
	return res.StatusCode, answer.String()
}

func TestCreatingATournament(t *testing.T) {
	s := newServer(t)

	code, _ := createTournament(t, s, "", tournamentBody)
	assert.Equal(t, http.StatusForbidden, code, "without a user")

	code, _ = createTournament(t, s, "organizer", `{"name": "x", "clocks": {"rounds": 301, "final": 420}}`)
	assert.Equal(t, http.StatusBadRequest, code, "a clock that is not a step")

	code, _ = createTournament(t, s, "organizer", `{"name": "x", "prize": 100}`)
	assert.Equal(t, http.StatusBadRequest, code, "something it does not know")

	code, _ = createTournament(t, s, "organizer", strings.Repeat(" ", 5000))
	assert.Equal(t, http.StatusBadRequest, code, "too long")

	code, body := createTournament(t, s, "organizer", tournamentBody)
	require.Equal(t, http.StatusOK, code)
	var answer map[string]string
	require.NoError(t, json.Unmarshal([]byte(body), &answer))
	assert.Len(t, answer["id"], 6)

	_, res, err := websocket.DefaultDialer.Dial(wsURL(s, "/tournaments/NOPE00"), cookie("organizer"))
	require.Error(t, err)
	assert.Equal(t, http.StatusNotFound, res.StatusCode)
}

func wsURL(s *httptest.Server, path string) string {
	return "ws" + strings.TrimPrefix(s.URL, "http") + path
}

func cookie(user string) http.Header {
	return http.Header{"Cookie": {"cirya-user=" + user}}
}

// The organizer, following its tournament
type organizer struct {
	t        *testing.T
	conn     *websocket.Conn
	messages chan map[string]any
}

func organize(t *testing.T, s *httptest.Server) (*organizer, string) {
	code, body := createTournament(t, s, "organizer", tournamentBody)
	require.Equal(t, http.StatusOK, code)
	var answer map[string]string
	json.Unmarshal([]byte(body), &answer)
	return follow(t, s, answer["id"]), answer["id"]
}

// The organizer comes to its tournament
func follow(t *testing.T, s *httptest.Server, code string) *organizer {
	conn, _, err := websocket.DefaultDialer.Dial(wsURL(s, "/tournaments/"+code), cookie("organizer"))
	require.NoError(t, err)
	t.Cleanup(func() { conn.Close() })

	o := &organizer{t: t, conn: conn, messages: make(chan map[string]any, 10000)}

	go func() {
		defer close(o.messages)

		for {
			var msg map[string]any

			if err := conn.ReadJSON(&msg); err != nil {
				return
			}

			o.messages <- msg
		}
	}()

	return o
}

func (o *organizer) send(kind string, params map[string]any) {
	require.NoError(o.t, o.conn.WriteJSON(map[string]any{"type": kind, "params": params}))
}

// Waits for a message whose tournament passes the check, and gives it
func (o *organizer) until(check func(tournament map[string]any) bool) map[string]any {
	o.t.Helper()
	timeout := time.After(tournamentTimeout)

	for {
		select {
		case msg, ok := <-o.messages:
			require.True(o.t, ok, "the connection of the organizer ended")

			if msg["type"] == "Error" {
				o.t.Fatalf("the organizer got an error: %v", msg["params"])
			}

			if tournament, ok := msg["tournament"].(map[string]any); ok && check(tournament) {
				return tournament
			}

		case <-timeout:
			o.t.Fatal("timeout following the tournament")
		}
	}
}

func entrants(tournament map[string]any) int {
	return len(tournament["entrants"].([]any))
}

// Bots enter, the organizer starts the tournament when they are all in, and
// everybody follows it to its end. Gives the tournament as it ended and the
// champion each bot heard of
func playTournament(t *testing.T, s *httptest.Server, system string, bots int) (map[string]any, []int) {
	o, code := organize(t, s)
	o.send("ChangeFormat", map[string]any{"system": system, "maxPlayers": 8})
	o.until(func(tm map[string]any) bool { return tm["format"].(map[string]any)["system"] == system })

	ctx, cancel := context.WithTimeout(context.Background(), tournamentTimeout)
	defer cancel()
	server := bot.Server(s.URL)
	champions := make([]int, bots)
	var wg sync.WaitGroup

	for i := 0; i < bots; i++ {
		wg.Add(1)

		go func(i int) {
			defer wg.Done()
			user, err := bot.NewUser(ctx, server)

			if !assert.NoError(t, err) {
				return
			}

			champion, err := bot.PlayTournament(ctx, server, user, code, bot.Options{Name: fmt.Sprintf("bot %d", i+1)})
			assert.NoError(t, err, "bot %d", i+1)
			champions[i] = champion
		}(i)
	}

	o.until(func(tm map[string]any) bool { return entrants(tm) == bots })
	o.send("StartTournament", nil)
	final := o.until(func(tm map[string]any) bool { return tm["state"] == "FINISHED" })
	wg.Wait()

	return final, champions
}

// Checks a tournament that has ended: every game has a result, the room of
// each game says the same, and the champion won the final
func checkTheEnd(t *testing.T, s *httptest.Server, tm map[string]any, champions []int) {
	t.Helper()
	results := map[string]string{"WHITE": "WIN_1", "BLACK": "WIN_2", "DRAW": "DRAW"}
	var games []map[string]any

	for _, r := range tm["rounds"].([]any) {
		for _, g := range r.(map[string]any)["games"].([]any) {
			games = append(games, g.(map[string]any))
		}
	}

	final := tm["final"].(map[string]any)
	games = append(games, final)

	for _, g := range games {
		require.NotEmpty(t, g["result"], "round %v, table %v", g["round"], g["table"])
		watcher := connect(t, s, g["room"].(string), "watcher")
		assert.Equal(t, results[g["result"].(string)], watcher.status["state"], "the room of round %v, table %v", g["round"], g["table"])
	}

	winner := final["black"]

	if final["result"] == "WHITE" {
		winner = final["white"]
	}

	assert.Equal(t, winner, tm["champion"])

	for i, champion := range champions {
		assert.Equal(t, int(tm["champion"].(float64)), champion, "what bot %d heard", i+1)
	}
}

func TestBotsPlayATournament(t *testing.T) {
	for _, c := range []struct {
		system string
		bots   int
		rounds int
	}{
		{"SWISS", 8, 3}, {"SWISS", 7, 3}, {"LEAGUE", 5, 5}, {"LEAGUE", 6, 5}, {"KNOCKOUT", 8, 2}, {"KNOCKOUT", 5, 2},
	} {
		t.Run(fmt.Sprintf("%s of %d", c.system, c.bots), func(t *testing.T) {
			t.Parallel()
			s := newServer(t)
			tm, champions := playTournament(t, s, c.system, c.bots)
			assert.Len(t, tm["rounds"], c.rounds)
			checkTheEnd(t, s, tm, champions)
		})
	}
}

// The store looks for idle rooms all the time while a tournament makes the
// rooms of its games and they tell it their results. Nothing waits forever
func TestATournamentWhileIdleRoomsEnd(t *testing.T) {
	store := app.NewStore()
	s := httptest.NewServer(api.New(store))
	t.Cleanup(s.Close)
	stop := make(chan struct{})
	var looking sync.WaitGroup
	looking.Add(1)

	go func() {
		defer looking.Done()

		for {
			select {
			case <-stop:
				return
			default:
				store.EndIdleRooms(time.Hour)
			}
		}
	}()

	tm, champions := playTournament(t, s, "SWISS", 8)
	close(stop)
	looking.Wait()
	checkTheEnd(t, s, tm, champions)
}

// A ninth bot does not get in a tournament of eight
func TestAFullTournament(t *testing.T) {
	s := newServer(t)
	o, code := organize(t, s)
	o.send("ChangeFormat", map[string]any{"maxPlayers": 4})
	o.until(func(tm map[string]any) bool { return tm["format"].(map[string]any)["maxPlayers"] == 4.0 })

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	server := bot.Server(s.URL)
	errs := make(chan error, 5)

	for i := 0; i < 5; i++ {
		go func(i int) {
			user, _ := bot.NewUser(ctx, server)
			_, err := bot.PlayTournament(ctx, server, user, code, bot.Options{Name: fmt.Sprintf("bot %d", i)})
			errs <- err
		}(i)
	}

	select {
	case err := <-errs:
		assert.ErrorIs(t, err, bot.ErrNotPlaying, "the fifth one hears it is full")
	case <-time.After(tournamentTimeout):
		t.Fatal("nobody was refused")
	}

	assert.Equal(t, 4, entrants(o.until(func(tm map[string]any) bool { return entrants(tm) == 4 })))
}
