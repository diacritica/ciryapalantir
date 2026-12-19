// Package tournament holds the rules of a tournament: the lobby where the
// players come in, the format the organizer chooses there, the rounds with
// their pairings, the standings and the final.
//
// It knows nothing of connections, rooms or time, and it is not safe for
// concurrent use: whoever owns a Tournament has to use it from one goroutine
// at a time. In the server, app.TournamentRoom is that owner.
package tournament

import (
	"fmt"
	"slices"
	"strings"
	"unicode/utf8"
)

// User is who sends a request, the user of the cookie. It is never shown:
// the entrants are told apart by their number
type User string

// State is where a tournament is:
//
//	LOBBY → ROUNDS → FINAL → FINISHED
//
// In the lobby the players come and go and the organizer chooses the format.
// Starting it takes the players there are, and the rounds follow one another
// until the two first meet in the final.
type State string

const (
	Lobby    State = "LOBBY"
	Rounds   State = "ROUNDS"
	Final    State = "FINAL"
	Finished State = "FINISHED"
)

// System is how the players are paired in the rounds before the final
type System string

const (
	// Each round pairs players with the same points who have not met yet
	Swiss System = "SWISS"
	// Everybody plays everybody once
	League System = "LEAGUE"
	// The loser of each game is out, until two are left for the final
	Knockout System = "KNOCKOUT"
)

var systems = []System{Swiss, League, Knockout}

// The players a tournament can be made for, and the fewest it can start with
var MaxPlayers = []int{4, 8, 16, 32, 64}

const (
	MinPlayers        = 4
	defaultMaxPlayers = 16
	// Characters of a name, of the tournament or of a player
	maxName = 32
)

// The seconds each player has in a game of the tournament
var Clocks = []int{180, 300, 420, 600, 900}

// Config is what the organizer gives when the tournament is made, and does
// not change
type Config struct {
	Name      string `json:"name"`
	Organizer string `json:"organizer"`
	// Seconds for each player in the games of the rounds and in the final
	Clocks struct {
		Rounds int `json:"rounds"`
		Final  int `json:"final"`
	} `json:"clocks"`
	// The Henneth Annûn rule, in the games of the rounds and in the final
	HennethAnnun struct {
		Rounds bool `json:"rounds"`
		Final  bool `json:"final"`
	} `json:"hennethAnnun"`
}

// Format is how the tournament is played, chosen in the lobby
type Format struct {
	System System `json:"system"`
	// Rounds before the final. Only the Swiss system lets the organizer
	// choose them: a league and a knockout need as many as they need
	Rounds     int `json:"rounds"`
	MaxPlayers int `json:"maxPlayers"`
}

// FormatChange holds what changes of the format: nil does not change. Rounds
// only applies to the Swiss system, and 0 goes back to the recommended ones
type FormatChange struct {
	System     *System
	Rounds     *int
	MaxPlayers *int
}

// Entrant is a player of the tournament. The number tells them apart, in the
// order they came in, which is also their seed
type Entrant struct {
	ID   int    `json:"id"`
	Name string `json:"name"`
	user User
}

// Tournament is one tournament, from its lobby to its champion
type Tournament struct {
	config    Config
	organizer User
	format    Format
	// The rounds the organizer chose for a Swiss tournament, 0 for the
	// recommended ones
	chosenRounds int
	state        State

	// In the lobby, everyone who is in; once started, the players
	entrants []*Entrant
	lastID   int

	rounds []*Round
	// The league is known from the start: every round of it
	schedule [][]pair
	// The places of the knockout bracket in the last round, see knockoutRound
	bracket  []int
	final    *Game
	champion *Entrant
}

// New makes a tournament in its lobby, organized by the user
func New(organizer User, config Config) (*Tournament, error) {
	config.Name = strings.TrimSpace(config.Name)
	config.Organizer = strings.TrimSpace(config.Organizer)

	switch {
	case utf8.RuneCountInString(config.Name) > maxName:
		return nil, refuse(CodeBadRequest, "the name of the tournament has more than %d characters", maxName)
	case utf8.RuneCountInString(config.Organizer) > maxName:
		return nil, refuse(CodeBadRequest, "the name of the organizer has more than %d characters", maxName)
	case !slices.Contains(Clocks, config.Clocks.Rounds) || !slices.Contains(Clocks, config.Clocks.Final):
		return nil, refuse(CodeBadRequest, "the clocks have to be one of %v seconds", Clocks)
	}

	return &Tournament{
		config:    config,
		organizer: organizer,
		format:    Format{System: Swiss, MaxPlayers: defaultMaxPlayers},
		state:     Lobby,
	}, nil
}

func (t *Tournament) State() State {
	return t.state
}

func (t *Tournament) Config() Config {
	return t.config
}

// Organizer is the user who organizes the tournament
func (t *Tournament) Organizer() User {
	return t.organizer
}

// IsOrganizer tells whether the user organizes the tournament
func (t *Tournament) IsOrganizer(user User) bool {
	return user == t.organizer
}

// EntrantOf is the entrant of the user, if the user plays
func (t *Tournament) EntrantOf(user User) (*Entrant, bool) {
	for _, e := range t.entrants {
		if e.user == user {
			return e, true
		}
	}

	return nil, false
}

// Player is the entrant with that number, and its user
func (t *Tournament) Player(id int) (Entrant, User, bool) {
	if e := t.entrant(id); e != nil {
		return *e, e.user, true
	}

	return Entrant{}, "", false
}

// Join puts the user in the tournament, in the lobby. Joining again only
// changes the name, and then rejoined is true. Who organizes does not play
func (t *Tournament) Join(user User, name string) (entrant *Entrant, rejoined bool, err error) {
	name = strings.TrimSpace(name)

	switch {
	case t.state != Lobby:
		return nil, false, refuse(CodeStarted, "the tournament has already started")
	case user == t.organizer:
		return nil, false, refuse(CodeOrganizer, "who organizes the tournament does not play it")
	case name == "":
		return nil, false, refuse(CodeBadRequest, "a player needs a name")
	case utf8.RuneCountInString(name) > maxName:
		return nil, false, refuse(CodeBadRequest, "the name has more than %d characters", maxName)
	}

	if e, ok := t.EntrantOf(user); ok {
		e.Name = name
		return e, true, nil
	}

	if len(t.entrants) >= t.format.MaxPlayers {
		return nil, false, refuse(CodeFull, "the tournament is full: %d players", t.format.MaxPlayers)
	}

	t.lastID++
	e := &Entrant{ID: t.lastID, Name: name, user: user}
	t.entrants = append(t.entrants, e)
	return e, false, nil
}

// Leave takes the user out of the lobby
func (t *Tournament) Leave(user User) (*Entrant, error) {
	if t.state != Lobby {
		return nil, refuse(CodeStarted, "the tournament has already started")
	}

	e, ok := t.EntrantOf(user)

	if !ok {
		return nil, refuse(CodeNotEntered, "you are not in the tournament")
	}

	t.drop(e.ID)
	return e, nil
}

// Remove takes an entrant out of the lobby. Only the organizer can
func (t *Tournament) Remove(user User, id int) (*Entrant, error) {
	if err := t.checkOrganizer(user); err != nil {
		return nil, err
	}

	if t.state != Lobby {
		return nil, refuse(CodeStarted, "the tournament has already started")
	}

	i := slices.IndexFunc(t.entrants, func(e *Entrant) bool { return e.ID == id })

	if i < 0 {
		return nil, refuse(CodeNotEntered, "there is no player %d", id)
	}

	e := t.entrants[i]
	t.drop(id)
	return e, nil
}

func (t *Tournament) drop(id int) {
	t.entrants = slices.DeleteFunc(t.entrants, func(e *Entrant) bool { return e.ID == id })
}

// ChangeFormat sets the system, the rounds or the most players, or some of
// them, in the lobby. Only the organizer can, and never below the players
// already in
func (t *Tournament) ChangeFormat(user User, change FormatChange) (Format, error) {
	if err := t.checkOrganizer(user); err != nil {
		return t.Format(), err
	}

	if t.state != Lobby {
		return t.Format(), refuse(CodeStarted, "the tournament has already started")
	}

	format, chosen := t.format, t.chosenRounds

	if change.System != nil {
		if !slices.Contains(systems, *change.System) {
			return t.Format(), refuse(CodeBadRequest, "the system has to be one of %v", systems)
		}

		format.System = *change.System
	}

	if change.MaxPlayers != nil {
		switch {
		case !slices.Contains(MaxPlayers, *change.MaxPlayers):
			return t.Format(), refuse(CodeBadRequest, "the most players have to be one of %v", MaxPlayers)
		case *change.MaxPlayers < len(t.entrants):
			return t.Format(), refuse(CodeBadRequest, "there are already %d players", len(t.entrants))
		}

		format.MaxPlayers = *change.MaxPlayers
	}

	if change.Rounds != nil {
		switch {
		case format.System != Swiss:
			return t.Format(), refuse(CodeBadRequest, "only a Swiss tournament lets you choose its rounds")
		case *change.Rounds < 0 || *change.Rounds > maxRounds(format.MaxPlayers):
			return t.Format(), refuse(CodeBadRequest, "the rounds have to be between 1 and %d", maxRounds(format.MaxPlayers))
		}

		chosen = *change.Rounds
	}

	t.format, t.chosenRounds = format, chosen
	return t.Format(), nil
}

// Format is the format as it is now, with the rounds it would have if it
// started with the players there are
func (t *Tournament) Format() Format {
	format := t.format
	format.Rounds = t.roundsFor(max(len(t.entrants), MinPlayers))
	return format
}

// The rounds before the final for that many players. The organizer's choice
// for a Swiss tournament, as long as there are players enough to play it
// without repeating opponents
func (t *Tournament) roundsFor(players int) int {
	if t.format.System == Swiss && t.chosenRounds > 0 {
		return min(t.chosenRounds, maxRounds(players))
	}

	return RecommendedRounds(players, t.format.System)
}

// RecommendedRounds are the rounds before the final that the system needs,
// or that it recommends in a Swiss tournament: as many as halvings to go
// from the players to one
func RecommendedRounds(players int, system System) int {
	switch system {
	case League:
		if players%2 == 1 {
			return players
		}

		return max(players-1, 1)
	case Knockout:
		return max(halvings(players)-1, 1)
	}

	return max(halvings(players), 1)
}

// The times a number has to be halved, rounding up, to get to one
func halvings(n int) int {
	count := 0

	for size := 1; size < n; size *= 2 {
		count++
	}

	return count
}

// The most rounds without two players meeting twice
func maxRounds(players int) int {
	return max(players-1, 1)
}

func (t *Tournament) checkOrganizer(user User) error {
	if user != t.organizer {
		return refuse(CodeNotOrganizer, "only who organizes the tournament can do that")
	}

	return nil
}

// ErrorCode is why a request is refused
type ErrorCode string

const (
	CodeBadRequest   ErrorCode = "BAD_MESSAGE"
	CodeStarted      ErrorCode = "TOURNAMENT_STARTED"
	CodeNotStarted   ErrorCode = "TOURNAMENT_NOT_STARTED"
	CodeFull         ErrorCode = "TOURNAMENT_FULL"
	CodeOrganizer    ErrorCode = "ORGANIZER_DOES_NOT_PLAY"
	CodeNotOrganizer ErrorCode = "NOT_THE_ORGANIZER"
	CodeNotEntered   ErrorCode = "NOT_ENTERED"
	CodeTooFew       ErrorCode = "TOO_FEW_PLAYERS"
	CodeNoGame       ErrorCode = "NO_SUCH_GAME"
)

// Error is a request the tournament refuses, with the reason
type Error struct {
	Code ErrorCode
	Text string
}

func (e *Error) Error() string {
	return string(e.Code) + ": " + e.Text
}

func refuse(code ErrorCode, format string, args ...any) *Error {
	return &Error{Code: code, Text: fmt.Sprintf(format, args...)}
}
