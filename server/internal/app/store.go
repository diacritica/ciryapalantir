package app

import (
	"fmt"
	"log"
	"sync"
	"time"

	"cirya.me/server/internal/tournament"
)

// Store keeps the rooms and the tournaments by code. With an archive they
// are kept as they change, come back after a restart, and can be seen again
// once they have ended; without one they live in memory. Those left without
// clients end after a while.
//
// The lock only guards the maps. It is never held while waiting for a room
// or a tournament, which may be waiting for the store themselves: a
// tournament makes the rooms of its games
type Store struct {
	mu          sync.Mutex
	rooms       map[ID]*Room
	tournaments map[ID]*TournamentRoom

	// Nil keeps nothing
	archive Archive

	// The time the players of a game of a tournament have to get ready. It
	// does not change once there are tournaments; the tests make it shorter
	readyTime time.Duration
}

// NewStore makes a store that keeps nothing
func NewStore() *Store {
	return &Store{rooms: make(map[ID]*Room), tournaments: make(map[ID]*TournamentRoom), readyTime: ReadyTime}
}

// OpenStore makes a store that keeps everything in the archive, and brings
// back the rooms and the tournaments that had not ended
func OpenStore(archive Archive) (*Store, error) {
	return openStore(archive, ReadyTime)
}

func openStore(archive Archive, readyTime time.Duration) (*Store, error) {
	s := NewStore()
	s.archive, s.readyTime = archive, readyTime

	tournaments, rooms, err := archive.Open()

	if err != nil {
		return nil, fmt.Errorf("cannot read the archive: %w", err)
	}

	s.restore(tournaments, rooms)
	return s, nil
}

// Brings back what the archive had open. A record that cannot come back is
// left in the archive as it is, and the server goes on without it
func (s *Store) restore(tournaments []TournamentRecord, rooms []RoomRecord) {
	// The tournaments wait to run until their rooms are back, so that
	// nothing else reads them meanwhile
	var waiting []*TournamentRoom

	for _, record := range tournaments {
		t, err := tournament.Restore(record.Snapshot)

		if err != nil {
			log.Printf("tournament %s does not come back: %v", record.Code, err)
			continue
		}

		tr := buildTournamentRoom(record.Code, t, s, record.Created)
		s.tournaments[record.Code] = tr
		waiting = append(waiting, tr)
	}

	for _, record := range rooms {
		game, err := restoreGame(record.Game, s.readyTime)

		if err != nil {
			log.Printf("room %s does not come back: %v", record.Code, err)
			continue
		}

		keeping := &roomKeeping{tournament: record.Tournament, round: record.Round, table: record.Table}
		var report func(GameState, bool)
		reported := false

		if tr, ok := s.tournaments[record.Tournament]; ok {
			g, found := tr.t.GameAt(record.Round, record.Table)

			// A room the tournament no longer plays in, if it ever did, tells it nothing
			if found && g.Room == string(record.Code) {
				report = tr.reporter(record.Round, record.Table)
				reported = g.Result != ""
			}
		}

		room := buildRoom(record.Code, game, report, keeping, s.archive)
		room.reported = reported
		s.rooms[record.Code] = room
	}

	for _, tr := range waiting {
		tr.remakeRooms()
	}

	for _, tr := range waiting {
		go tr.run()
	}

	for _, r := range s.rooms {
		go r.run()
	}

	log.Printf("%d tournaments and %d rooms came back", len(s.tournaments), len(s.rooms))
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
	return s.addRoom(func(code ID) *Room {
		return buildRoom(code, NewGame(), nil, &roomKeeping{}, s.archive)
	})
}

// Makes the room of a game of a tournament, which tells it how it ended
func (s *Store) createGameRoom(game *Game, keeping *roomKeeping, report func(GameState, bool)) *Room {
	return s.addRoom(func(code ID) *Room { return buildRoom(code, game, report, keeping, s.archive) })
}

func (s *Store) addRoom(build func(ID) *Room) *Room {
	s.mu.Lock()
	defer s.mu.Unlock()

	code := s.freeCode(func(code ID) bool {
		_, live := s.rooms[code]
		return live || s.taken(code, Archive.RoomCodeTaken)
	})

	r := build(code)
	s.rooms[code] = r
	go r.run()
	return r
}

// Makes again, with the same code, the room of a game the tournament is
// playing. Only while the store brings things back
func (s *Store) remakeGameRoom(code ID, game *Game, keeping *roomKeeping, report func(GameState, bool)) {
	s.rooms[code] = buildRoom(code, game, report, keeping, s.archive)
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

	code := s.freeCode(func(code ID) bool {
		_, live := s.tournaments[code]
		return live || s.taken(code, Archive.TournamentCodeTaken)
	})

	tr := buildTournamentRoom(code, t, s, time.Now())
	s.tournaments[code] = tr
	go tr.run()
	return tr, nil
}

// A code that is not taken
func (s *Store) freeCode(taken func(ID) bool) ID {
	for {
		if code := randomCode(roomCodeLength); !taken(code) {
			return code
		}
	}
}

// Whether the archive ever gave the code. When the archive cannot tell, the
// code is taken: another one will do
func (s *Store) taken(code ID, ask func(Archive, ID) (bool, error)) bool {
	if s.archive == nil {
		return false
	}

	taken, err := ask(s.archive, code)

	if err != nil {
		log.Printf("cannot tell whether %s was given: %v", code, err)
		return true
	}

	return taken
}

// Something that ends once it has been idle for long enough, or when the
// server stops
type idler interface {
	EndIfEmptySince(since time.Time) bool
	stop()
}

// EndIdleRooms ends the rooms and the tournaments that have had no clients
// for that long, and tells how many there were
func (s *Store) EndIdleRooms(idle time.Duration) int {
	since := time.Now().Add(-idle)
	end := func(one idler) bool { return one.EndIfEmptySince(since) }
	return endIdle(s, s.rooms, end) + endIdle(s, s.tournaments, end)
}

// Stop ends every room and every tournament without closing them in the
// archive, as a restart would; a store with the same archive brings them
// back. The store is not to be used after it
func (s *Store) Stop() {
	end := func(one idler) bool { one.stop(); return true }

	// The tournaments first, so that none makes rooms meanwhile
	endIdle(s, s.tournaments, end)
	endIdle(s, s.rooms, end)
}

// Asks each one out of the lock, then takes those that ended out of the map
func endIdle[T idler](s *Store, all map[ID]T, end func(idler) bool) int {
	s.mu.Lock()
	found := make(map[ID]T, len(all))

	for code, one := range all {
		found[code] = one
	}

	s.mu.Unlock()

	var ended []ID

	for code, one := range found {
		if end(one) {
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
