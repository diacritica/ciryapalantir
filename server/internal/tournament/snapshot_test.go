package tournament

import (
	"encoding/json"
	"math/rand"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Through JSON and back, as the server keeps it
func roundTrip(t *testing.T, tournament *Tournament) *Tournament {
	t.Helper()
	data, err := json.Marshal(tournament.Snapshot())
	require.NoError(t, err)

	var snapshot Snapshot
	require.NoError(t, json.Unmarshal(data, &snapshot))

	restored, err := Restore(snapshot)
	require.NoError(t, err)
	return restored
}

// A tournament that is kept and brought back after every result plays the
// same as one that never was
func TestATournamentComesBackAsItWas(t *testing.T) {
	for _, system := range systems {
		for players := 4; players <= 13; players++ {
			random := rand.New(rand.NewSource(int64(players)))
			kept, never := withPlayers(t, players, system), withPlayers(t, players, system)
			kept = roundTrip(t, kept)

			progress, err := kept.Start(organizer)
			require.NoError(t, err)
			_, err = never.Start(organizer)
			require.NoError(t, err)

			for !progress.Finished {
				for _, g := range progress.Started {
					result, forfeit := []Result{WhiteWins, BlackWins, Drawn, Nobody}[random.Intn(4)], false
					kept = roundTrip(t, kept)

					progress, err = kept.Record(g.Round, g.Table, result, forfeit)
					require.NoError(t, err)
					_, err = never.Record(g.Round, g.Table, result, forfeit)
					require.NoError(t, err)
				}

				assert.Equal(t, never.Snapshot(), roundTrip(t, kept).Snapshot(), "%s of %d", system, players)
			}

			assert.Equal(t, never.Status(), kept.Status(), "%s of %d", system, players)
		}
	}
}

func TestTheLobbyComesBack(t *testing.T) {
	tournament := withPlayers(t, 5, Swiss)
	four := 4
	tournament.ChangeFormat(organizer, FormatChange{Rounds: &four})
	tournament.Leave("p2")

	restored := roundTrip(t, tournament)
	assert.Equal(t, tournament.Status(), restored.Status())
	assert.True(t, restored.IsOrganizer(organizer))

	e, rejoined, err := restored.Join("p3", "again")
	require.NoError(t, err)
	assert.True(t, rejoined, "the users come back with the players")
	assert.Equal(t, 3, e.ID)

	e, _, _ = restored.Join("p9", "new")
	assert.Equal(t, 6, e.ID, "numbers are still never given twice")
}

func TestABrokenSnapshot(t *testing.T) {
	snapshot := withPlayers(t, 4, Swiss).Snapshot()
	snapshot.State = "PLAYING"
	_, err := Restore(snapshot)
	assert.Error(t, err)

	tournament := withPlayers(t, 4, Swiss)
	tournament.Start(organizer)
	snapshot = tournament.Snapshot()
	snapshot.Rounds[0].Games[0].White = 99
	_, err = Restore(snapshot)
	assert.Error(t, err)
}
