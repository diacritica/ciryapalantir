// Package archive keeps the rooms, the tournaments and their images in a
// SQLite file, so that the server brings them back after a restart and they
// can be seen again once they have ended
package archive

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"cirya.me/server/internal/app"
	_ "modernc.org/sqlite"
)

// SQLite is the archive in a SQLite file. It is safe for concurrent use: one
// connection does everything, one statement after the other, which is
// plenty for a server of board games and keeps SQLite from being busy
type SQLite struct {
	db *sql.DB
}

var _ app.Archive = (*SQLite)(nil)

// What the file has, by version. A new version only adds to the last
var schema = []string{
	`CREATE TABLE rooms (
		code TEXT PRIMARY KEY,
		tournament TEXT NOT NULL DEFAULT '',
		record TEXT NOT NULL,
		open INTEGER NOT NULL DEFAULT 1,
		updated INTEGER NOT NULL
	);
	CREATE INDEX rooms_by_tournament ON rooms (tournament) WHERE tournament != '';
	CREATE INDEX open_rooms ON rooms (open) WHERE open;
	CREATE TABLE tournaments (
		code TEXT PRIMARY KEY,
		created INTEGER NOT NULL,
		record TEXT NOT NULL,
		open INTEGER NOT NULL DEFAULT 1,
		updated INTEGER NOT NULL
	);
	CREATE TABLE images (
		code TEXT PRIMARY KEY,
		png BLOB NOT NULL
	);`,
}

// Open opens the file, or makes it, and brings it to the last version
func Open(path string) (*SQLite, error) {
	db, err := sql.Open("sqlite", "file:"+path+"?_pragma=busy_timeout(5000)&_pragma=journal_mode(WAL)&_pragma=synchronous(NORMAL)&_pragma=foreign_keys(ON)")

	if err != nil {
		return nil, err
	}

	db.SetMaxOpenConns(1)
	a := &SQLite{db: db}

	if err := a.migrate(); err != nil {
		db.Close()
		return nil, fmt.Errorf("the archive %s: %w", path, err)
	}

	return a, nil
}

func (a *SQLite) Close() error {
	return a.db.Close()
}

func (a *SQLite) migrate() error {
	var version int

	if err := a.db.QueryRow("PRAGMA user_version").Scan(&version); err != nil {
		return err
	}

	if version > len(schema) {
		return fmt.Errorf("it is version %d, newer than this server, which knows up to %d", version, len(schema))
	}

	for ; version < len(schema); version++ {
		tx, err := a.db.Begin()

		if err != nil {
			return err
		}

		if _, err := tx.Exec(schema[version]); err != nil {
			tx.Rollback()
			return fmt.Errorf("version %d: %w", version+1, err)
		}

		// PRAGMA takes no parameters
		if _, err := tx.Exec(fmt.Sprintf("PRAGMA user_version = %d", version+1)); err != nil {
			tx.Rollback()
			return err
		}

		if err := tx.Commit(); err != nil {
			return err
		}
	}

	return nil
}

func now() int64 {
	return time.Now().UnixMilli()
}

func (a *SQLite) SaveRoom(r app.RoomRecord) error {
	data, err := json.Marshal(r)

	if err != nil {
		return err
	}

	_, err = a.db.Exec(`INSERT INTO rooms (code, tournament, record, updated) VALUES (?, ?, ?, ?)
		ON CONFLICT (code) DO UPDATE SET record = excluded.record, updated = excluded.updated`,
		r.Code, r.Tournament, data, now())
	return err
}

func (a *SQLite) CloseRoom(code app.ID) error {
	_, err := a.db.Exec("UPDATE rooms SET open = 0 WHERE code = ?", code)
	return err
}

func (a *SQLite) SaveTournament(r app.TournamentRecord) error {
	data, err := json.Marshal(r)

	if err != nil {
		return err
	}

	_, err = a.db.Exec(`INSERT INTO tournaments (code, created, record, updated) VALUES (?, ?, ?, ?)
		ON CONFLICT (code) DO UPDATE SET record = excluded.record, updated = excluded.updated`,
		r.Code, r.Created.UnixMilli(), data, now())
	return err
}

func (a *SQLite) CloseTournament(code app.ID) error {
	_, err := a.db.Exec("UPDATE tournaments SET open = 0 WHERE code = ?", code)
	return err
}

func (a *SQLite) RoomCodeTaken(code app.ID) (bool, error) {
	return a.exists("SELECT 1 FROM rooms WHERE code = ?", code)
}

// A tournament that only has an image also took its code
func (a *SQLite) TournamentCodeTaken(code app.ID) (bool, error) {
	return a.exists("SELECT 1 FROM tournaments WHERE code = ? UNION SELECT 1 FROM images WHERE code = ?", code, code)
}

func (a *SQLite) exists(query string, args ...any) (bool, error) {
	var one int
	err := a.db.QueryRow(query, args...).Scan(&one)

	if errors.Is(err, sql.ErrNoRows) {
		return false, nil
	}

	return err == nil, err
}

func (a *SQLite) Open() ([]app.TournamentRecord, []app.RoomRecord, error) {
	tournaments, err := a.tournaments("WHERE t.open")

	if err != nil {
		return nil, nil, err
	}

	rooms, err := a.rooms("SELECT record FROM rooms WHERE open ORDER BY updated")
	return tournaments, rooms, err
}

func (a *SQLite) Tournaments() ([]app.TournamentRecord, error) {
	return a.tournaments("")
}

func (a *SQLite) Tournament(code app.ID) (app.TournamentRecord, bool, error) {
	found, err := a.tournaments("WHERE t.code = ?", code)

	if err != nil || len(found) == 0 {
		return app.TournamentRecord{}, false, err
	}

	return found[0], true, nil
}

func (a *SQLite) tournaments(where string, args ...any) ([]app.TournamentRecord, error) {
	rows, err := a.db.Query(`SELECT t.record, i.code IS NOT NULL FROM tournaments t
		LEFT JOIN images i ON i.code = t.code `+where+` ORDER BY t.created DESC`, args...)

	if err != nil {
		return nil, err
	}

	defer rows.Close()
	var found []app.TournamentRecord

	for rows.Next() {
		var data []byte
		var record app.TournamentRecord

		if err := rows.Scan(&data, &record.HasImage); err != nil {
			return nil, err
		}

		if err := json.Unmarshal(data, &record); err != nil {
			return nil, fmt.Errorf("a tournament that cannot be read: %w", err)
		}

		found = append(found, record)
	}

	return found, rows.Err()
}

func (a *SQLite) TournamentRooms(code app.ID) ([]app.RoomRecord, error) {
	return a.rooms("SELECT record FROM rooms WHERE tournament = ? ORDER BY updated", code)
}

func (a *SQLite) Room(code app.ID) (app.RoomRecord, bool, error) {
	found, err := a.rooms("SELECT record FROM rooms WHERE code = ?", code)

	if err != nil || len(found) == 0 {
		return app.RoomRecord{}, false, err
	}

	return found[0], true, nil
}

func (a *SQLite) rooms(query string, args ...any) ([]app.RoomRecord, error) {
	rows, err := a.db.Query(query, args...)

	if err != nil {
		return nil, err
	}

	defer rows.Close()
	var found []app.RoomRecord

	for rows.Next() {
		var data []byte

		if err := rows.Scan(&data); err != nil {
			return nil, err
		}

		var record app.RoomRecord

		if err := json.Unmarshal(data, &record); err != nil {
			return nil, fmt.Errorf("a room that cannot be read: %w", err)
		}

		found = append(found, record)
	}

	return found, rows.Err()
}

func (a *SQLite) SaveImage(code app.ID, png []byte) error {
	_, err := a.db.Exec(`INSERT INTO images (code, png) VALUES (?, ?)
		ON CONFLICT (code) DO UPDATE SET png = excluded.png`, code, png)
	return err
}

func (a *SQLite) Image(code app.ID) ([]byte, error) {
	var png []byte
	err := a.db.QueryRow("SELECT png FROM images WHERE code = ?", code).Scan(&png)

	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}

	return png, err
}
