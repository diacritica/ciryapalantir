package api

import (
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"

	"cirya.me/server/internal/app"
	"github.com/gorilla/mux"
)

// Gives the image of a tournament to its organizer: see doc/Protocol.md
func (s *server) setImage(w http.ResponseWriter, r *http.Request) {
	user, ok := userOf(r)

	if !ok {
		http.Error(w, "the cirya-user cookie is missing", http.StatusForbidden)
		return
	}

	// One byte more than allowed tells that there was more
	data, err := io.ReadAll(io.LimitReader(r.Body, app.MaxImageBytes+1))

	if err != nil {
		http.Error(w, "the image did not arrive", http.StatusBadRequest)
		return
	}

	err = s.store.SetImage(app.ID(mux.Vars(r)["code"]), user, data)

	switch {
	case err == nil:
		w.WriteHeader(http.StatusNoContent)
	case errors.Is(err, app.ErrNoTournament):
		http.Error(w, err.Error(), http.StatusNotFound)
	case errors.Is(err, app.ErrNotOrganizer):
		http.Error(w, err.Error(), http.StatusForbidden)
	case errors.Is(err, app.ErrBadImage), errors.Is(err, app.ErrLargeImage):
		http.Error(w, err.Error(), http.StatusBadRequest)
	default:
		s.failed(w, "the image of a tournament", err)
	}
}

func (s *server) image(w http.ResponseWriter, r *http.Request) {
	png, err := s.store.Image(app.ID(mux.Vars(r)["code"]))

	switch {
	case err != nil:
		s.failed(w, "the image of a tournament", err)
	case png == nil:
		http.Error(w, "the tournament has no image", http.StatusNotFound)
	default:
		w.Header().Set("Content-Type", "image/png")
		w.Write(png)
	}
}

func (s *server) archivedTournaments(w http.ResponseWriter, r *http.Request) {
	list, err := s.store.TournamentList()

	if err != nil {
		s.failed(w, "the tournaments", err)
		return
	}

	writeJSON(w, list)
}

func (s *server) archivedTournament(w http.ResponseWriter, r *http.Request) {
	tournament, found, err := s.store.TournamentArchive(app.ID(mux.Vars(r)["code"]))

	switch {
	case err != nil:
		s.failed(w, "a tournament", err)
	case !found:
		http.Error(w, "there is no such tournament", http.StatusNotFound)
	default:
		writeJSON(w, tournament)
	}
}

func (s *server) archivedGame(w http.ResponseWriter, r *http.Request) {
	game, found, err := s.store.GameArchive(app.ID(mux.Vars(r)["code"]))

	switch {
	case err != nil:
		s.failed(w, "a game", err)
	case !found:
		http.Error(w, "there is no such game", http.StatusNotFound)
	default:
		writeJSON(w, game)
	}
}

// A server that keeps nothing has nothing to give; any other failure is the
// server's, and only the log tells it
func (s *server) failed(w http.ResponseWriter, what string, err error) {
	if errors.Is(err, app.ErrNoArchive) {
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	}

	log.Printf("%s: %v", what, err)
	http.Error(w, "the archive failed", http.StatusInternalServerError)
}

func writeJSON(w http.ResponseWriter, value any) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(value)
}
