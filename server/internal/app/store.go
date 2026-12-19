package app

import (
	"log"
	"sync"
	"time"

	"cirya.me/server/internal/tournament"
)

// Store keeps the rooms and the tournaments in memory, by code. A restart
// loses them, and those left without clients end after a while.
//
// The lock only guards the maps. It is never held while waiting for a room
// or a tournament, which may be waiting for the store themselves: a
// tournament makes the rooms of its games
type Store struct {
	mu          sync.Mutex
	rooms       map[ID]*Room
	tournaments map[ID]*TournamentRoom

	// The time the players of a game of a tournament have to get ready. It
	// does not change once there are tournaments; the tests make it shorter
	readyTime time.Duration
}

func NewStore() *Store {
	return &Store{rooms: make(map[ID]*Room), tournaments: make(map[ID]*TournamentRoom), readyTime: ReadyTime}
}

// Room returns the room with the given code, if there is one
func (s *Store) Room(code ID) (*Room, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()

	r, ok := s.rooms[code]
	return r, ok
}

// CreateRoom makes a room with a code no other room has
func (s *Store) CreateRoom() *Room {
	return s.addRoom(func(code ID) *Room { return NewRoom(code) })
}

// Makes the room of a game of a tournament, which tells it how it ended
func (s *Store) createGameRoom(game *Game, report func(GameState, bool)) *Room {
	return s.addRoom(func(code ID) *Room { return newRoom(code, game, report) })
}

func (s *Store) addRoom(build func(ID) *Room) *Room {
	s.mu.Lock()
	defer s.mu.Unlock()

	for {
		code := randomCode(roomCodeLength)

		if _, taken := s.rooms[code]; !taken {
			r := build(code)
			s.rooms[code] = r
			return r
		}
	}
}

// Tournament returns the tournament with the given code, if there is one
func (s *Store) Tournament(code ID) (*TournamentRoom, bool) {
	s.mu.Lock()
	defer s.mu.Unlock()

	t, ok := s.tournaments[code]
	return t, ok
}

// CreateTournament makes a tournament organized by the user, in its lobby
func (s *Store) CreateTournament(organizer ID, config tournament.Config) (*TournamentRoom, error) {
	t, err := tournament.New(tournament.User(organizer), config)

	if err != nil {
		return nil, err
	}

	s.mu.Lock()
	defer s.mu.Unlock()

	for {
		code := randomCode(roomCodeLength)

		if _, taken := s.tournaments[code]; !taken {
			room := newTournamentRoom(code, t, s)
			s.tournaments[code] = room
			return room, nil
		}
	}
}

// Something that ends once it has been idle for long enough
type idler interface {
	EndIfEmptySince(since time.Time) bool
}

// EndIdleRooms ends the rooms and the tournaments that have had no clients
// for that long, and tells how many there were
func (s *Store) EndIdleRooms(idle time.Duration) int {
	since := time.Now().Add(-idle)
	return endIdle(s, s.rooms, since) + endIdle(s, s.tournaments, since)
}

// Asks each one out of the lock, then takes those that ended out of the map
func endIdle[T idler](s *Store, all map[ID]T, since time.Time) int {
	s.mu.Lock()
	found := make(map[ID]T, len(all))

	for code, one := range all {
		found[code] = one
	}

	s.mu.Unlock()

	var ended []ID

	for code, one := range found {
		if one.EndIfEmptySince(since) {
			ended = append(ended, code)
		}
	}

	s.mu.Lock()
	defer s.mu.Unlock()

	for _, code := range ended {
		delete(all, code)
	}

	return len(ended)
}

// EndIdleRoomsEvery looks for idle rooms with that period, for as long as
// the server runs
func (s *Store) EndIdleRoomsEvery(period, idle time.Duration) {
	for range time.Tick(period) {
		if ended := s.EndIdleRooms(idle); ended > 0 {
			log.Printf("ended %d rooms and tournaments without clients for %s", ended, idle)
		}
	}
}
