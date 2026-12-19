package tournament

import "fmt"

// Snapshot is the whole tournament, users included, to keep it and bring it
// back as it was. Unlike Status it is not for the clients: the users are
// the cookies of the players
type Snapshot struct {
	Config       Config         `json:"config"`
	Organizer    User           `json:"organizer"`
	Format       Format         `json:"format"`
	ChosenRounds int            `json:"chosenRounds"`
	State        State          `json:"state"`
	Entrants     []SavedEntrant `json:"entrants"`
	LastID       int            `json:"lastId"`
	Rounds       []Round        `json:"rounds"`
	Schedule     [][]SavedPair  `json:"schedule,omitempty"`
	Bracket      []int          `json:"bracket,omitempty"`
	Final        *Game          `json:"final,omitempty"`
	Champion     int            `json:"champion,omitempty"`
}

// SavedEntrant is an entrant with its user
type SavedEntrant struct {
	ID   int    `json:"id"`
	Name string `json:"name"`
	User User   `json:"user"`
}

// SavedPair is a game of the schedule of a league
type SavedPair struct {
	White int `json:"white"`
	Black int `json:"black"`
}

// Snapshot copies the tournament, sharing nothing with it
func (t *Tournament) Snapshot() Snapshot {
	status := t.Status()
	s := Snapshot{
		Config:       t.config,
		Organizer:    t.organizer,
		Format:       t.format,
		ChosenRounds: t.chosenRounds,
		State:        t.state,
		LastID:       t.lastID,
		Rounds:       status.Rounds,
		Bracket:      append([]int(nil), t.bracket...),
		Final:        status.Final,
		Champion:     status.Champion,
	}

	for _, e := range t.entrants {
		s.Entrants = append(s.Entrants, SavedEntrant{ID: e.ID, Name: e.Name, User: e.user})
	}

	for _, round := range t.schedule {
		var pairs []SavedPair

		for _, p := range round {
			pairs = append(pairs, SavedPair{White: p.white, Black: p.black})
		}

		s.Schedule = append(s.Schedule, pairs)
	}

	return s
}

// Restore brings back a tournament from its snapshot
func Restore(s Snapshot) (*Tournament, error) {
	t := &Tournament{
		config:       s.Config,
		organizer:    s.Organizer,
		format:       s.Format,
		chosenRounds: s.ChosenRounds,
		state:        s.State,
		lastID:       s.LastID,
		bracket:      append([]int(nil), s.Bracket...),
	}

	for _, e := range s.Entrants {
		t.entrants = append(t.entrants, &Entrant{ID: e.ID, Name: e.Name, user: e.User})
	}

	for _, round := range s.Schedule {
		var pairs []pair

		for _, p := range round {
			pairs = append(pairs, pair{white: p.White, black: p.Black})
		}

		t.schedule = append(t.schedule, pairs)
	}

	for _, r := range s.Rounds {
		round := &Round{Number: r.Number, Byes: append([]int{}, r.Byes...)}

		for _, g := range r.Games {
			copied := *g
			round.Games = append(round.Games, &copied)
		}

		t.rounds = append(t.rounds, round)
	}

	if s.Final != nil {
		copied := *s.Final
		t.final = &copied
	}

	if s.Champion != 0 {
		t.champion = t.entrant(s.Champion)
	}

	if err := t.check(); err != nil {
		return nil, fmt.Errorf("the tournament cannot be restored: %w", err)
	}

	return t, nil
}

// What has to hold for a restored tournament to go on
func (t *Tournament) check() error {
	switch t.state {
	case Lobby, Rounds, Final, Finished:
	default:
		return fmt.Errorf("unknown state %q", t.state)
	}

	known := make(map[int]bool)

	for _, e := range t.entrants {
		if e.ID <= 0 || e.ID > t.lastID || known[e.ID] {
			return fmt.Errorf("player %d is not valid", e.ID)
		}

		known[e.ID] = true
	}

	for _, g := range append(t.games(), t.final) {
		if g != nil && (!known[g.White] || !known[g.Black]) {
			return fmt.Errorf("round %d, table %d has an unknown player", g.Round, g.Table)
		}
	}

	switch {
	case t.state == Rounds && len(t.rounds) == 0:
		return fmt.Errorf("playing rounds without any")
	case (t.state == Final || t.state == Finished) && t.final == nil && t.format.System != Knockout:
		return fmt.Errorf("%s without a final", t.state)
	case t.format.System == League && t.state != Lobby && len(t.schedule) < len(t.rounds):
		return fmt.Errorf("a league without its schedule")
	case t.champion == nil && t.state == Finished && t.final != nil && t.final.Winner() != 0:
		return fmt.Errorf("finished without its champion")
	}

	return nil
}
