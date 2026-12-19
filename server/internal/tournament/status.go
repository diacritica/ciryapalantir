package tournament

// Status is the whole tournament as everyone sees it. It is a copy: it
// shares nothing with the tournament, so it can go to other goroutines
type Status struct {
	State    State     `json:"state"`
	Config   Config    `json:"config"`
	Format   Format    `json:"format"`
	Entrants []Entrant `json:"entrants"`
	// The rounds played and the one being played
	Rounds    []Round    `json:"rounds"`
	Standings []Standing `json:"standings"`
	Final     *Game      `json:"final,omitempty"`
	// The id of the champion once it is over, 0 before
	Champion int `json:"champion,omitempty"`
}

func (t *Tournament) Status() Status {
	status := Status{
		State:     t.state,
		Config:    t.config,
		Format:    t.Format(),
		Entrants:  make([]Entrant, len(t.entrants)),
		Rounds:    make([]Round, len(t.rounds)),
		Standings: t.Standings(),
	}

	if t.state != Lobby {
		status.Format = t.format
	}

	for i, e := range t.entrants {
		status.Entrants[i] = *e
	}

	for i, r := range t.rounds {
		status.Rounds[i] = Round{Number: r.Number, Byes: append([]int{}, r.Byes...), Games: make([]*Game, len(r.Games))}

		for j, g := range r.Games {
			copied := *g
			status.Rounds[i].Games[j] = &copied
		}
	}

	if t.final != nil {
		copied := *t.final
		status.Final = &copied
	}

	if t.champion != nil {
		status.Champion = t.champion.ID
	}

	return status
}
