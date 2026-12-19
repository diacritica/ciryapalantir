// Package api serves the HTTP endpoints and the websockets of the rooms
package api

import (
	"encoding/json"
	"net/http"

	"cirya.me/server/internal/app"
	"cirya.me/server/internal/tournament"
	"github.com/gorilla/mux"
)

type server struct {
	store *app.Store
}

// New returns the handler of the whole server:
//
//	GET /              redirects to the game
//	/game/...          the web export of the game, which gives the browser a user
//	GET /check         answers OK while the server is up
//	PUT /users         the user of the cookie, created if needed
//	PUT /rooms         a new room
//	GET /rooms/{code}  the websocket of a room, see doc/Protocol.md
//	PUT /tournaments         a new tournament, organized by the user of the cookie
//	GET /tournaments/{code}  the websocket of a tournament
//	PUT /tournaments/{code}/image  the image of a tournament, from its organizer
//	GET /tournaments/{code}/image  the image of a tournament, a PNG
//	GET /archive/tournaments          the tournaments kept, from the last made
//	GET /archive/tournaments/{code}   a tournament kept, with its games
//	GET /archive/games/{code}         a game kept, by the code of its room
func New(store *app.Store) http.Handler {
	s := &server{store: store}
	r := mux.NewRouter()
	game := http.StripPrefix("/game", http.FileServer(http.Dir("./static")))

	r.HandleFunc("/", s.index).Methods(http.MethodGet)
	r.PathPrefix("/game").Handler(withUser(game))
	r.HandleFunc("/check", cors(s.check)).Methods(http.MethodGet, http.MethodOptions)
	r.HandleFunc("/users", cors(s.user)).Methods(http.MethodPut, http.MethodOptions)
	r.HandleFunc("/rooms", cors(s.createRoom)).Methods(http.MethodPut, http.MethodOptions)
	r.HandleFunc("/rooms/{code}", cors(s.roomSocket)).Methods(http.MethodGet, http.MethodOptions)
	r.HandleFunc("/tournaments", cors(s.createTournament)).Methods(http.MethodPut, http.MethodOptions)
	r.HandleFunc("/tournaments/{code}", cors(s.tournamentSocket)).Methods(http.MethodGet, http.MethodOptions)
	r.HandleFunc("/tournaments/{code}/image", cors(s.setImage)).Methods(http.MethodPut, http.MethodOptions)
	r.HandleFunc("/tournaments/{code}/image", cors(s.image)).Methods(http.MethodGet)
	r.HandleFunc("/archive/tournaments", cors(s.archivedTournaments)).Methods(http.MethodGet, http.MethodOptions)
	r.HandleFunc("/archive/tournaments/{code}", cors(s.archivedTournament)).Methods(http.MethodGet, http.MethodOptions)
	r.HandleFunc("/archive/games/{code}", cors(s.archivedGame)).Methods(http.MethodGet, http.MethodOptions)
	r.Use(mux.CORSMethodMiddleware(r))

	return r
}

func (s *server) index(w http.ResponseWriter, r *http.Request) {
	http.Redirect(w, r, "/game/index.html", http.StatusFound)
}

func (s *server) check(w http.ResponseWriter, r *http.Request) {
	w.Write([]byte("OK"))
}

func (s *server) user(w http.ResponseWriter, r *http.Request) {
	user, ok := userOf(r)

	if !ok {
		user = newUser(w)
	}

	writeID(w, user)
}

func (s *server) createRoom(w http.ResponseWriter, r *http.Request) {
	writeID(w, s.store.CreateRoom().Code())
}

// The most a request to create a tournament can take
const maxTournamentRequest = 4096

// Creates a tournament with what its organizer chose: see doc/Protocol.md
func (s *server) createTournament(w http.ResponseWriter, r *http.Request) {
	user, ok := userOf(r)

	if !ok {
		http.Error(w, "the cirya-user cookie is missing", http.StatusForbidden)
		return
	}

	var config tournament.Config
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxTournamentRequest))
	decoder.DisallowUnknownFields()

	if err := decoder.Decode(&config); err != nil {
		http.Error(w, "the tournament is not valid JSON: "+err.Error(), http.StatusBadRequest)
		return
	}

	t, err := s.store.CreateTournament(user, config)

	if err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}

	writeID(w, t.Code())
}

func writeID(w http.ResponseWriter, id app.ID) {
	writeJSON(w, map[string]app.ID{"id": id})
}
