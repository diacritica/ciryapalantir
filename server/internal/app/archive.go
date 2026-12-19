package app

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"image"
	_ "image/jpeg"
	"image/png"
	"log"
	"time"

	"cirya.me/server/internal/tournament"
)

// Archive keeps the rooms, the tournaments and their images beyond the life
// of the server, so they come back after a restart and can be seen again
// once they are over. The store works without one, in memory.
//
// The rooms and the tournaments call it from their goroutines, so it has to
// be safe for concurrent use. It must never call back into the store.
type Archive interface {
	SaveRoom(RoomRecord) error
	// The room ended for lack of clients: it does not come back
	CloseRoom(code ID) error
	SaveTournament(TournamentRecord) error
	CloseTournament(code ID) error

	// Whether a code was ever given, to a room or to a tournament
	RoomCodeTaken(code ID) (bool, error)
	TournamentCodeTaken(code ID) (bool, error)

	// The rooms and the tournaments that were not closed, to bring back
	Open() ([]TournamentRecord, []RoomRecord, error)

	// What was kept, closed or not; false when there is nothing. The
	// tournaments come from the last made
	Tournaments() ([]TournamentRecord, error)
	Tournament(code ID) (TournamentRecord, bool, error)
	TournamentRooms(code ID) ([]RoomRecord, error)
	Room(code ID) (RoomRecord, bool, error)

	// The image of a tournament, a PNG; nil when it has none
	SaveImage(code ID, png []byte) error
	Image(code ID) ([]byte, error)
}

// ErrNoArchive is the answer to what needs an archive, in a store without one
var ErrNoArchive = errors.New("this server keeps nothing")

// What was last kept of a room or a tournament, to keep it again only when
// it changes. Only used from its goroutine
type kept struct {
	data []byte
}

// Tells whether the record differs from what was last kept, and takes it
// as kept when it does
func (k *kept) changed(record any) bool {
	data, err := json.Marshal(record)

	if err != nil {
		log.Printf("cannot keep %T: %v", record, err)
		return false
	}

	if string(data) == string(k.data) {
		return false
	}

	k.data = data
	return true
}

// GameArchive is a game as anyone can see it once it is kept: the moves,
// the players by name and how it ended
type GameArchive struct {
	Code       ID           `json:"code"`
	Tournament ID           `json:"tournament,omitempty"`
	Round      int          `json:"round,omitempty"`
	Table      int          `json:"table,omitempty"`
	Config     GameConfig   `json:"config"`
	Players    map[int]Seat `json:"players"`
	State      GameState    `json:"state"`
	Moves      []string     `json:"moves"`
	Condition  string       `json:"winCondition,omitempty"`
	Forfeited  bool         `json:"forfeited,omitempty"`
}

// TournamentArchive is a tournament as anyone can see it once it is kept,
// with all its games
type TournamentArchive struct {
	tournament.Status
	Code  ID            `json:"code"`
	Image bool          `json:"image"`
	Games []GameArchive `json:"games"`
}

// TournamentEntry is a tournament in the list of those kept
type TournamentEntry struct {
	Code      ID               `json:"code"`
	Name      string           `json:"name"`
	Organizer string           `json:"organizer"`
	Created   time.Time        `json:"created"`
	State     tournament.State `json:"state"`
	Players   int              `json:"players"`
	Champion  string           `json:"champion,omitempty"`
	Image     bool             `json:"image"`
}

// TournamentList gives every tournament kept, from the last made
func (s *Store) TournamentList() ([]TournamentEntry, error) {
	if s.archive == nil {
		return nil, ErrNoArchive
	}

	records, err := s.archive.Tournaments()

	if err != nil {
		return nil, err
	}

	list := make([]TournamentEntry, 0, len(records))

	for _, r := range records {
		entry := TournamentEntry{
			Code: r.Code, Name: r.Snapshot.Config.Name, Organizer: r.Snapshot.Config.Organizer,
			Created: r.Created, State: r.Snapshot.State, Players: len(r.Snapshot.Entrants), Image: r.HasImage,
		}

		for _, e := range r.Snapshot.Entrants {
			if e.ID == r.Snapshot.Champion {
				entry.Champion = e.Name
			}
		}

		list = append(list, entry)
	}

	return list, nil
}

func gameArchive(r RoomRecord) GameArchive {
	g := GameArchive{
		Code: r.Code, Tournament: r.Tournament, Round: r.Round, Table: r.Table,
		Config: r.Game.Config, Players: make(map[int]Seat), State: r.Game.State,
		Moves: r.Game.Moves, Condition: string(r.Game.Condition), Forfeited: r.Game.Forfeited,
	}

	if g.Moves == nil {
		g.Moves = make([]string, 0)
	}

	for player, seat := range r.Game.Seats {
		g.Players[player] = Seat{Name: seat.Name, Color: seat.Color, Ready: seat.Ready}
	}

	return g
}

// GameArchive gives the game kept with that code
func (s *Store) GameArchive(code ID) (GameArchive, bool, error) {
	if s.archive == nil {
		return GameArchive{}, false, ErrNoArchive
	}

	r, ok, err := s.archive.Room(code)

	if err != nil || !ok {
		return GameArchive{}, false, err
	}

	return gameArchive(r), true, nil
}

// TournamentArchive gives the tournament kept with that code, with its games
func (s *Store) TournamentArchive(code ID) (TournamentArchive, bool, error) {
	if s.archive == nil {
		return TournamentArchive{}, false, ErrNoArchive
	}

	r, ok, err := s.archive.Tournament(code)

	if err != nil || !ok {
		return TournamentArchive{}, false, err
	}

	t, err := tournament.Restore(r.Snapshot)

	if err != nil {
		return TournamentArchive{}, false, err
	}

	rooms, err := s.archive.TournamentRooms(code)

	if err != nil {
		return TournamentArchive{}, false, err
	}

	archive := TournamentArchive{Status: t.Status(), Code: code, Image: r.HasImage, Games: make([]GameArchive, 0, len(rooms))}

	for _, room := range rooms {
		archive.Games = append(archive.Games, gameArchive(room))
	}

	return archive, true, nil
}

// Image gives the image of the tournament, nil when it has none
func (s *Store) Image(code ID) ([]byte, error) {
	if s.archive == nil {
		return nil, ErrNoArchive
	}

	return s.archive.Image(code)
}

// The largest image a tournament can have, on each side, and the most its
// file can take before it is decoded
const (
	MaxImageSide  = 1024
	MaxImageBytes = 2 << 20
)

// Errors of SetImage. A tournament that is not there is ErrNoTournament
var (
	ErrNoTournament = errors.New("there is no such tournament")
	ErrNotOrganizer = errors.New("only the organizer changes the image")
	ErrBadImage     = errors.New("the image is not a PNG or a JPEG")
	ErrLargeImage   = fmt.Errorf("the image is larger than %d×%d", MaxImageSide, MaxImageSide)
)

// SetImage gives the tournament an image, PNG or JPEG, which is kept as a
// PNG made again from its pixels. Only its organizer can, while the
// tournament is live
func (s *Store) SetImage(code, user ID, data []byte) error {
	if s.archive == nil {
		return ErrNoArchive
	}

	tr, ok := s.Tournament(code)

	if !ok {
		return ErrNoTournament
	}

	if tr.organizer != user {
		return ErrNotOrganizer
	}

	png, err := cleanImage(data)

	if err != nil {
		return err
	}

	return s.archive.SaveImage(code, png)
}

// Decodes the image, once its size is known to be reasonable, and encodes
// its pixels again as a PNG: whatever else the file had stays out
func cleanImage(data []byte) ([]byte, error) {
	if len(data) > MaxImageBytes {
		return nil, ErrLargeImage
	}

	config, format, err := image.DecodeConfig(bytes.NewReader(data))

	if err != nil || format != "png" && format != "jpeg" {
		return nil, ErrBadImage
	}

	if config.Width < 1 || config.Height < 1 || config.Width > MaxImageSide || config.Height > MaxImageSide {
		return nil, ErrLargeImage
	}

	decoded, _, err := image.Decode(bytes.NewReader(data))

	if err != nil {
		return nil, ErrBadImage
	}

	var out bytes.Buffer

	if err := png.Encode(&out, decoded); err != nil {
		return nil, err
	}

	return out.Bytes(), nil
}
