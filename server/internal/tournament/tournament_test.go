package tournament

import (
	"fmt"
	"math/rand"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const organizer User = "organizer"

func config() Config {
	var c Config
	c.Name, c.Organizer = "Torneo de Invierno", "nauta"
	c.Clocks.Rounds, c.Clocks.Final = 300, 420
	c.HennethAnnun.Final = true
	return c
}

func newTournament(t *testing.T) *Tournament {
	tournament, err := New(organizer, config())
	require.NoError(t, err)
	return tournament
}

// A tournament with that many players in its lobby, users p1, p2…
func withPlayers(t *testing.T, players int, system System) *Tournament {
	tournament := newTournament(t)
	most := 64

	_, err := tournament.ChangeFormat(organizer, FormatChange{System: &system, MaxPlayers: &most})
	require.NoError(t, err)

	for i := 1; i <= players; i++ {
		_, _, err := tournament.Join(User(fmt.Sprintf("p%d", i)), fmt.Sprintf("player %d", i))
		require.NoError(t, err)
	}

	return tournament
}

func code(t *testing.T, err error) ErrorCode {
	t.Helper()
	var refused *Error
	require.ErrorAs(t, err, &refused)
	return refused.Code
}

func TestNewChecksTheConfig(t *testing.T) {
	c := config()
	c.Clocks.Rounds = 301
	_, err := New(organizer, c)
	assert.Equal(t, CodeBadRequest, code(t, err), "a clock that is not one of the steps")

	c = config()
	c.Name = "  Torneo  "
	tournament, err := New(organizer, c)
	require.NoError(t, err)
	assert.Equal(t, "Torneo", tournament.Config().Name)
	assert.Equal(t, Lobby, tournament.State())
}

func TestPlayersComeAndGo(t *testing.T) {
	tournament := newTournament(t)

	alice, rejoined, err := tournament.Join("alice", "Alice")
	require.NoError(t, err)
	assert.False(t, rejoined)
	assert.Equal(t, 1, alice.ID)

	bob, _, err := tournament.Join("bob", "Bob")
	require.NoError(t, err)
	assert.Equal(t, 2, bob.ID)

	again, rejoined, err := tournament.Join("alice", "Alicia")
	require.NoError(t, err)
	assert.True(t, rejoined, "joining again only changes the name")
	assert.Equal(t, 1, again.ID)
	assert.Equal(t, "Alicia", tournament.Status().Entrants[0].Name)

	_, _, err = tournament.Join(organizer, "nauta")
	assert.Equal(t, CodeOrganizer, code(t, err))

	_, _, err = tournament.Join("carol", "   ")
	assert.Equal(t, CodeBadRequest, code(t, err))

	_, err = tournament.Leave("alice")
	require.NoError(t, err)
	_, err = tournament.Leave("alice")
	assert.Equal(t, CodeNotEntered, code(t, err))

	carol, _, err := tournament.Join("carol", "Carol")
	require.NoError(t, err)
	assert.Equal(t, 3, carol.ID, "numbers are never given twice")
	assert.Equal(t, []Entrant{*bob, *carol}, tournament.Status().Entrants)
}

func TestOnlyTheOrganizerRemoves(t *testing.T) {
	tournament := newTournament(t)
	alice, _, _ := tournament.Join("alice", "Alice")
	tournament.Join("bob", "Bob")

	_, err := tournament.Remove("bob", alice.ID)
	assert.Equal(t, CodeNotOrganizer, code(t, err))

	removed, err := tournament.Remove(organizer, alice.ID)
	require.NoError(t, err)
	assert.Equal(t, "Alice", removed.Name)

	_, err = tournament.Remove(organizer, alice.ID)
	assert.Equal(t, CodeNotEntered, code(t, err))
	assert.Len(t, tournament.Status().Entrants, 1)
}

func TestTheTournamentFills(t *testing.T) {
	tournament := withPlayers(t, 0, Swiss)
	four := 4
	_, err := tournament.ChangeFormat(organizer, FormatChange{MaxPlayers: &four})
	require.NoError(t, err)

	for i := 1; i <= 4; i++ {
		_, _, err := tournament.Join(User(fmt.Sprint(i)), "player")
		require.NoError(t, err)
	}

	_, _, err = tournament.Join("5", "player")
	assert.Equal(t, CodeFull, code(t, err))

	_, _, err = tournament.Join("4", "renamed")
	assert.NoError(t, err, "who is in can still change the name")

	eight := 8
	_, err = tournament.ChangeFormat(organizer, FormatChange{MaxPlayers: &eight})
	require.NoError(t, err)
	_, _, err = tournament.Join("5", "player")
	assert.NoError(t, err)

	_, err = tournament.ChangeFormat(organizer, FormatChange{MaxPlayers: &four})
	assert.Equal(t, CodeBadRequest, code(t, err), "never below the players already in")
}

func TestTheFormatIsTheOrganizers(t *testing.T) {
	tournament := withPlayers(t, 7, Swiss)
	assert.Equal(t, Format{System: Swiss, Rounds: 3, MaxPlayers: 64}, tournament.Format())

	league := League
	_, err := tournament.ChangeFormat("p1", FormatChange{System: &league})
	assert.Equal(t, CodeNotOrganizer, code(t, err))

	format, err := tournament.ChangeFormat(organizer, FormatChange{System: &league})
	require.NoError(t, err)
	assert.Equal(t, 7, format.Rounds, "a league of seven: everybody rests once")

	five := 5
	_, err = tournament.ChangeFormat(organizer, FormatChange{Rounds: &five})
	assert.Equal(t, CodeBadRequest, code(t, err), "a league has the rounds it needs")

	swiss := Swiss
	format, err = tournament.ChangeFormat(organizer, FormatChange{System: &swiss, Rounds: &five})
	require.NoError(t, err)
	assert.Equal(t, 5, format.Rounds)

	tournament.Remove(organizer, 7)
	tournament.Remove(organizer, 6)
	assert.Equal(t, 4, tournament.Format().Rounds, "with five players, no more than four rounds")

	zero := 0
	format, _ = tournament.ChangeFormat(organizer, FormatChange{Rounds: &zero})
	assert.Equal(t, 3, format.Rounds, "0 goes back to the recommended rounds")

	wrong := System("RANDOM")
	_, err = tournament.ChangeFormat(organizer, FormatChange{System: &wrong})
	assert.Equal(t, CodeBadRequest, code(t, err))
}

// The same rounds the lobby of the game recommends
func TestRecommendedRounds(t *testing.T) {
	cases := []struct {
		players int
		system  System
		rounds  int
	}{
		{4, Swiss, 2}, {7, Swiss, 3}, {16, Swiss, 4}, {18, Swiss, 5}, {64, Swiss, 6},
		{6, League, 5}, {7, League, 7}, {4, League, 3},
		{4, Knockout, 1}, {6, Knockout, 2}, {8, Knockout, 2}, {9, Knockout, 3}, {64, Knockout, 5},
	}

	for _, c := range cases {
		assert.Equal(t, c.rounds, RecommendedRounds(c.players, c.system), "%d players, %s", c.players, c.system)
	}
}

func TestStarting(t *testing.T) {
	tournament := withPlayers(t, 3, Swiss)

	_, err := tournament.Start("p1")
	assert.Equal(t, CodeNotOrganizer, code(t, err))

	_, err = tournament.Start(organizer)
	assert.Equal(t, CodeTooFew, code(t, err))

	tournament.Join("p4", "player 4")
	progress, err := tournament.Start(organizer)
	require.NoError(t, err)
	assert.Len(t, progress.Started, 2)
	assert.Equal(t, Rounds, tournament.State())

	_, err = tournament.Start(organizer)
	assert.Equal(t, CodeStarted, code(t, err))

	_, _, err = tournament.Join("p5", "late")
	assert.Equal(t, CodeStarted, code(t, err), "the players are the ones there were")

	_, err = tournament.Leave("p1")
	assert.Equal(t, CodeStarted, code(t, err))
}

func TestRecordingResults(t *testing.T) {
	tournament := withPlayers(t, 4, Swiss)

	_, err := tournament.Record(1, 1, WhiteWins, false)
	assert.Equal(t, CodeNotStarted, code(t, err))

	tournament.Start(organizer)

	_, err = tournament.Record(1, 3, WhiteWins, false)
	assert.Equal(t, CodeNoGame, code(t, err))
	_, err = tournament.Record(2, 1, WhiteWins, false)
	assert.Equal(t, CodeNoGame, code(t, err), "a round that has not started")
	_, err = tournament.Record(1, 1, "WON", false)
	assert.Equal(t, CodeBadRequest, code(t, err))

	progress, err := tournament.Record(1, 1, WhiteWins, false)
	require.NoError(t, err)
	assert.Empty(t, progress.Started, "waiting for the other game")

	_, err = tournament.Record(1, 1, BlackWins, false)
	assert.Equal(t, CodeNoGame, code(t, err), "a result is only given once")

	progress, err = tournament.Record(1, 2, Drawn, false)
	require.NoError(t, err)
	assert.Len(t, progress.Started, 2, "the second round starts")
	assert.Equal(t, 2, progress.Started[0].Round)
}

// The status is a copy that can be read while the tournament goes on
func TestTheStatusIsACopy(t *testing.T) {
	tournament := withPlayers(t, 4, Swiss)
	tournament.Start(organizer)
	status := tournament.Status()

	status.Rounds[0].Games[0].Result = WhiteWins
	status.Entrants[0].Name = "changed"

	assert.Equal(t, Pending, tournament.Status().Rounds[0].Games[0].Result)
	assert.Equal(t, "player 1", tournament.Status().Entrants[0].Name)
}

// Plays the whole tournament with random results, checking each round as
// it starts, and gives the final
func playAll(t *testing.T, tournament *Tournament, random *rand.Rand, check func(round Round)) *Game {
	t.Helper()
	final := playWith(t, tournament, func() (Result, bool) {
		return []Result{WhiteWins, BlackWins, Drawn}[random.Intn(3)], false
	}, check)
	require.NotNil(t, final)
	status := tournament.Status()
	assert.Equal(t, final.Winner(), status.Champion)
	return final
}

// Plays the whole tournament with the results given, checking each round
// as it starts, and gives the final, if there was one
func playWith(t *testing.T, tournament *Tournament, result func() (Result, bool), check func(round Round)) *Game {
	t.Helper()
	progress, err := tournament.Start(organizer)
	require.NoError(t, err)

	for !progress.Finished {
		require.NotEmpty(t, progress.Started, "something has to be played")
		status := tournament.Status()

		if tournament.State() == Rounds {
			check(status.Rounds[len(status.Rounds)-1])
		}

		var next Progress

		for _, g := range progress.Started {
			outcome, forfeit := result()
			next, err = tournament.Record(g.Round, g.Table, outcome, forfeit)
			require.NoError(t, err)
		}

		progress = next
	}

	status := tournament.Status()
	assert.Equal(t, Finished, status.State)

	if progress.Champion != nil {
		assert.Equal(t, progress.Champion.ID, status.Champion)
	} else {
		assert.Zero(t, status.Champion)
	}

	return status.Final
}

// Each player plays once in each round, or rests
func checkEveryoneOnce(t *testing.T, tournament *Tournament, round Round) {
	t.Helper()
	seen := make(map[int]int)

	for _, g := range round.Games {
		seen[g.White]++
		seen[g.Black]++
	}

	for _, id := range round.Byes {
		seen[id]++
	}

	for id, times := range seen {
		assert.Equal(t, 1, times, "round %d: player %d", round.Number, id)
	}
}

func TestALeague(t *testing.T) {
	for players := 4; players <= 13; players++ {
		random := rand.New(rand.NewSource(int64(players)))
		tournament := withPlayers(t, players, League)
		met := make(map[[2]int]int)
		rested := make(map[int]int)
		whites := make(map[int]int)

		final := playAll(t, tournament, random, func(round Round) {
			checkEveryoneOnce(t, tournament, round)
			assert.Len(t, round.Byes, players%2, "%d players, round %d", players, round.Number)

			for _, g := range round.Games {
				met[[2]int{min(g.White, g.Black), max(g.White, g.Black)}]++
				whites[g.White]++
			}

			for _, id := range round.Byes {
				rested[id]++
			}
		})

		assert.Len(t, tournament.Status().Rounds, RecommendedRounds(players, League))
		assert.Len(t, met, players*(players-1)/2, "%d players: every pair meets", players)

		for pair, times := range met {
			assert.Equal(t, 1, times, "%d players: %v meet once", players, pair)
		}

		for id := 1; id <= players; id++ {
			assert.Equal(t, players%2, rested[id], "%d players: player %d rests", players, id)
			assert.InDelta(t, float64(players-1)/2, float64(whites[id]), 1, "%d players: the whites of %d", players, id)
		}

		checkTheFinal(t, tournament, final)
	}
}

func TestASwissTournament(t *testing.T) {
	for players := 4; players <= 40; players++ {
		for seed := int64(0); seed < 3; seed++ {
			random := rand.New(rand.NewSource(seed*100 + int64(players)))
			tournament := withPlayers(t, players, Swiss)
			met := make(map[[2]int]bool)
			rested := make(map[int]bool)
			balance := make(map[int]int)

			final := playAll(t, tournament, random, func(round Round) {
				checkEveryoneOnce(t, tournament, round)
				assert.Len(t, round.Games, players/2)

				for _, g := range round.Games {
					key := [2]int{min(g.White, g.Black), max(g.White, g.Black)}
					assert.False(t, met[key], "%d players, round %d: %v met before", players, round.Number, key)
					met[key] = true
					balance[g.White]++
					balance[g.Black]--
				}

				for _, id := range round.Byes {
					assert.False(t, rested[id], "%d players: %d rests twice", players, id)
					rested[id] = true
				}
			})

			for id, b := range balance {
				assert.LessOrEqual(t, abs(b), 2, "%d players: the colours of %d", players, id)
			}

			assert.Len(t, tournament.Status().Rounds, RecommendedRounds(players, Swiss))
			checkTheFinal(t, tournament, final)
		}
	}
}

// With as many rounds as can be played without meeting twice
func TestALongSwissTournament(t *testing.T) {
	for _, players := range []int{6, 8, 10} {
		tournament := withPlayers(t, players, Swiss)
		most := players - 1
		_, err := tournament.ChangeFormat(organizer, FormatChange{Rounds: &most})
		require.NoError(t, err)
		playAll(t, tournament, rand.New(rand.NewSource(1)), func(round Round) {})
		assert.Len(t, tournament.Status().Rounds, most)
	}
}

func TestAKnockout(t *testing.T) {
	for players := 4; players <= 40; players++ {
		random := rand.New(rand.NewSource(int64(players)))
		tournament := withPlayers(t, players, Knockout)
		size := 1 << halvings(players)

		final := playAll(t, tournament, random, func(round Round) {
			checkEveryoneOnce(t, tournament, round)
			out := knockedOut(tournament.Status().Rounds[:round.Number-1])

			for _, g := range round.Games {
				assert.False(t, out[g.White] || out[g.Black], "%d players: someone who is out plays", players)
				assert.Less(t, g.White, g.Black, "the best seed plays white")
			}

			if round.Number == 1 {
				assert.Len(t, round.Byes, size-players, "%d players: who skips the first round", players)

				for _, id := range round.Byes {
					assert.LessOrEqual(t, id, size-players, "%d players: a bye goes to a best seed", players)
				}
			} else {
				assert.Empty(t, round.Byes)
				assert.Len(t, round.Games, size>>round.Number)
			}
		})

		status := tournament.Status()
		out := knockedOut(status.Rounds)
		assert.Len(t, status.Rounds, RecommendedRounds(players, Knockout))
		assert.Len(t, out, players-2, "%d players: two are left", players)
		assert.False(t, out[final.White] || out[final.Black], "%d players: the final is for the two left", players)
		assert.Less(t, final.White, final.Black)
	}
}

// Who has lost a game in those rounds
func knockedOut(rounds []Round) map[int]bool {
	out := make(map[int]bool)

	for _, r := range rounds {
		for _, g := range r.Games {
			if g.Winner() == g.White {
				out[g.Black] = true
			} else {
				out[g.White] = true
			}
		}
	}

	return out
}

// A draw in a knockout goes to black
func TestADrawGoesToBlack(t *testing.T) {
	tournament := withPlayers(t, 4, Knockout)
	progress, _ := tournament.Start(organizer)
	first, second := progress.Started[0], progress.Started[1]

	tournament.Record(1, first.Table, Drawn, false)
	progress, _ = tournament.Record(1, second.Table, WhiteWins, false)

	final := progress.Started[0]
	assert.Equal(t, 0, final.Round)
	assert.Equal(t, second.White, final.White, "the best seed left plays white")
	assert.Equal(t, first.Black, final.Black)

	progress, _ = tournament.Record(0, 1, Drawn, false)
	assert.Equal(t, first.Black, progress.Champion.ID)
}

// The two first of the standings meet in the final, and the first plays white
func checkTheFinal(t *testing.T, tournament *Tournament, final *Game) {
	t.Helper()
	standings := tournament.Standings()
	assert.Equal(t, standings[0].ID, final.White)
	assert.Equal(t, standings[1].ID, final.Black)
}

func TestStandings(t *testing.T) {
	tournament := withPlayers(t, 5, Swiss)
	progress, _ := tournament.Start(organizer)
	round := tournament.Status().Rounds[0]
	require.Len(t, round.Byes, 1)

	g1, g2 := progress.Started[0], progress.Started[1]
	points := func() map[int]float64 {
		points := make(map[int]float64)
		for _, s := range tournament.Standings() {
			points[s.ID] = s.Points
		}
		return points
	}

	tournament.Record(1, g1.Table, WhiteWins, false)
	assert.Equal(t, 2.0, points()[g1.White], "a win in a Swiss round is 2 points")
	assert.Equal(t, 0.0, points()[g1.Black])
	assert.Equal(t, 2.0, points()[round.Byes[0]], "resting in a Swiss round is a win")

	tournament.Record(1, g2.Table, Drawn, false)
	assert.Equal(t, 1.0, points()[g2.White], "and a draw 1")
	assert.Equal(t, 1.0, points()[g2.Black])
	standings := tournament.Standings()

	for i := 1; i < len(standings); i++ {
		assert.GreaterOrEqual(t, standings[i-1].Points, standings[i].Points)
	}
}

// A league keeps a point for a win and half for a draw
func TestLeagueStandings(t *testing.T) {
	tournament := withPlayers(t, 4, League)
	progress, _ := tournament.Start(organizer)
	g1, g2 := progress.Started[0], progress.Started[1]
	tournament.Record(1, g1.Table, BlackWins, false)
	tournament.Record(1, g2.Table, Drawn, false)

	points := make(map[int]float64)
	for _, s := range tournament.Standings() {
		points[s.ID] = s.Points
	}

	assert.Equal(t, 1.0, points[g1.Black])
	assert.Equal(t, 0.0, points[g1.White])
	assert.Equal(t, 0.5, points[g2.White])
	assert.Equal(t, 0.5, points[g2.Black])
}

func abs(n int) int {
	return max(n, -n)
}

// Games that nobody, or only one, got ready for, in every system and size:
// every tournament still ends, and nobody who lost a knockout plays again
func TestForfeits(t *testing.T) {
	for _, system := range systems {
		for players := 4; players <= 20; players++ {
			random := rand.New(rand.NewSource(int64(players)))
			tournament := withPlayers(t, players, system)

			final := playWith(t, tournament, func() (Result, bool) {
				switch random.Intn(5) {
				case 0:
					return Nobody, true
				case 1:
					return []Result{WhiteWins, BlackWins}[random.Intn(2)], true
				}
				return []Result{WhiteWins, BlackWins, Drawn}[random.Intn(3)], false
			}, func(round Round) {
				checkEveryoneOnce(t, tournament, round)

				if system == Knockout {
					out := knockedOut(tournament.Status().Rounds[:round.Number-1])

					for _, g := range round.Games {
						assert.False(t, out[g.White] || out[g.Black], "%s of %d: someone who is out plays", system, players)
					}

					for _, id := range round.Byes {
						assert.False(t, out[id], "%s of %d: someone who is out goes on", system, players)
					}
				}
			})

			status := tournament.Status()

			if final != nil {
				assert.Equal(t, final.Winner(), status.Champion, "%s of %d", system, players)
			}
		}
	}
}

func TestNobodyGetsReady(t *testing.T) {
	tournament := withPlayers(t, 4, Swiss)
	progress, _ := tournament.Start(organizer)
	g := progress.Started[0]
	tournament.Record(1, g.Table, Nobody, false)
	game := tournament.Status().Rounds[0].Games[0]
	assert.True(t, game.Forfeit, "nobody is always a forfeit")
	assert.Zero(t, game.Winner())

	for _, s := range tournament.Standings() {
		if s.ID == g.White || s.ID == g.Black {
			assert.Zero(t, s.Points, "both lose")
			assert.Equal(t, 1, s.Played)
		}
	}

	_, err := tournament.Record(1, progress.Started[1].Table, Drawn, true)
	assert.Equal(t, CodeBadRequest, code(t, err), "a draw is never a forfeit")
}

// A knockout where the last ones all lose ends without a champion, and one
// with a single player left has it as champion without a final
func TestAKnockoutThatRunsOut(t *testing.T) {
	tournament := withPlayers(t, 4, Knockout)
	tournament.Start(organizer)
	tournament.Record(1, 1, Nobody, true)
	progress, err := tournament.Record(1, 2, Nobody, true)
	require.NoError(t, err)
	assert.True(t, progress.Finished)
	assert.Nil(t, progress.Champion)
	assert.Nil(t, tournament.Status().Final)

	tournament = withPlayers(t, 4, Knockout)
	started, _ := tournament.Start(organizer)
	tournament.Record(1, 1, Nobody, true)
	progress, _ = tournament.Record(1, 2, BlackWins, true)
	assert.True(t, progress.Finished)
	assert.Equal(t, started.Started[1].Black, progress.Champion.ID)

	// Eight players: three games of the first round with nobody, so the one
	// who won goes on alone and meets nobody until the final
	tournament = withPlayers(t, 8, Knockout)
	started, _ = tournament.Start(organizer)
	for _, g := range started.Started[:3] {
		tournament.Record(1, g.Table, Nobody, true)
	}
	progress, _ = tournament.Record(1, started.Started[3].Table, WhiteWins, false)
	assert.True(t, progress.Finished, "only one is left")
	assert.Equal(t, started.Started[3].White, progress.Champion.ID)
}

// Neither player of the final gets ready: the tournament has no champion
func TestNobodyInTheFinal(t *testing.T) {
	tournament := withPlayers(t, 4, League)
	progress, _ := tournament.Start(organizer)

	for tournament.State() == Rounds {
		for _, g := range progress.Started {
			progress, _ = tournament.Record(g.Round, g.Table, WhiteWins, false)
		}
	}

	progress, err := tournament.Record(0, 1, Nobody, true)
	require.NoError(t, err)
	assert.True(t, progress.Finished)
	assert.Nil(t, progress.Champion)
	assert.Zero(t, tournament.Status().Champion)
}
