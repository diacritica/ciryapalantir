package app

import (
	"errors"
	"log"
	"runtime/debug"
	"time"

	"cirya.me/server/internal/tournament"
)

// TournamentRoom owns a tournament and the clients that follow it: the
// organizer, the players and whoever looks. Like a Room, everything that
// touches them runs in its goroutine, one message after the other, so the
// tournament needs no locks.
//
// Each game of the tournament is played in a Room of its own, which the
// tournament makes in the store. The room tells the tournament how its game
// ended through the results channel. Nothing in the tournament goroutine
// ever waits for a room, so a room waiting for the tournament cannot make
// them wait for each other.
type TournamentRoom struct {
	code  ID
	t     *tournament.Tournament
	store *Store
	// They never change, so anyone can read them
	organizer ID
	created   time.Time
	// What was last kept, when the store has an archive
	kept kept

	// False once the tournament has dropped the client, until it leaves
	clients map[*Client]bool
	// When the last client left or the last game ended, or when it was made
	idleSince time.Time

	register   chan *Client
	unregister chan *Client
	inbox      chan envelope
	results    chan gameResult
	idle       chan idleQuery
	// Closed when the tournament ends
	done chan struct{}
}

// How a game of the tournament ended, as its room tells it
type gameResult struct {
	round, table int
	state        GameState
	forfeit      bool
}

// TournamentView is the tournament as one client sees it
type TournamentView struct {
	tournament.Status
	Code ID `json:"code"`
	// The number of the client's player, 0 when the client does not play
	Me        int  `json:"me"`
	Organizer bool `json:"organizer"`
	// The players with a client connected now
	Online []int `json:"online"`
}

// Results waiting for the tournament: more than the games of a round
const resultsSize = 64

// Makes a tournament. It runs once its goroutine starts
func buildTournamentRoom(code ID, t *tournament.Tournament, store *Store, created time.Time) *TournamentRoom {
	return &TournamentRoom{
		code:       code,
		t:          t,
		store:      store,
		organizer:  ID(t.Organizer()),
		created:    created,
		clients:    make(map[*Client]bool),
		idleSince:  time.Now(),
		register:   make(chan *Client),
		unregister: make(chan *Client),
		inbox:      make(chan envelope, inboxSize),
		results:    make(chan gameResult, resultsSize),
		idle:       make(chan idleQuery),
		done:       make(chan struct{}),
	}
}

func (tr *TournamentRoom) Code() ID {
	return tr.code
}

// Join adds the client, which gets the status. Every Join needs a Leave
// when the connection ends. False when the tournament has ended
func (tr *TournamentRoom) Join(c *Client) bool {
	select {
	case tr.register <- c:
		return true
	case <-tr.done:
		return false
	}
}

// Leave takes the client out and closes it. Leaving twice is harmless
func (tr *TournamentRoom) Leave(c *Client) {
	select {
	case tr.unregister <- c:
	case <-tr.done:
	}
}

// Receive hands an action of the client to the tournament
func (tr *TournamentRoom) Receive(c *Client, m *Message) {
	select {
	case tr.inbox <- envelope{client: c, message: m}:
	case <-tr.done:
	}
}

// EndIfEmptySince ends the tournament when it has had no clients and no
// game has ended since then, and tells whether it did
func (tr *TournamentRoom) EndIfEmptySince(since time.Time) bool {
	return ask(tr.idle, tr.done, idleQuery{since: since})
}

// Ends the tournament as a restart would, with whoever follows it
func (tr *TournamentRoom) stop() {
	ask(tr.idle, tr.done, idleQuery{stop: true})
}

// What the room of a game calls to tell how it ended
func (tr *TournamentRoom) reporter(round, table int) func(GameState, bool) {
	return func(state GameState, forfeit bool) {
		tr.report(gameResult{round: round, table: table, state: state, forfeit: forfeit})
	}
}

// Called by the room of a game, from its goroutine. A tournament that has
// ended does not hear it
func (tr *TournamentRoom) report(result gameResult) {
	select {
	case tr.results <- result:
	case <-tr.done:
	}
}

func (tr *TournamentRoom) run() {
	tr.safely("keep", tr.keep)

	for {
		select {
		case c := <-tr.register:
			tr.clients[c] = true
			tr.safely("connect", func() { tr.onConnect(c) })

		case c := <-tr.unregister:
			active, known := tr.clients[c]

			if known {
				if active {
					close(c.send)
				}

				delete(tr.clients, c)
				tr.safely("disconnect", func() { tr.onDisconnect(c) })

				if len(tr.clients) == 0 {
					tr.idleSince = time.Now()
				}
			}

		case e := <-tr.inbox:
			tr.safely(string(e.message.Type), func() { tr.dispatch(e.message, e.client) })

		case result := <-tr.results:
			tr.idleSince = time.Now()
			tr.safely("result", func() { tr.onResult(result) })

		case q := <-tr.idle:
			if q.stop || len(tr.clients) == 0 && !tr.idleSince.After(q.since) {
				tr.end(q.stop)
				q.answer <- true
				return
			}

			q.answer <- false
		}

		tr.safely("keep", tr.keep)
	}
}

// Keeps the tournament when it changed
func (tr *TournamentRoom) keep() {
	if tr.store.archive == nil {
		return
	}

	record := TournamentRecord{Code: tr.code, Created: tr.created, Snapshot: tr.t.Snapshot()}

	if !tr.kept.changed(record) {
		return
	}

	if err := tr.store.archive.SaveTournament(record); err != nil {
		log.Printf("tournament %s: cannot keep it: %v", tr.code, err)
		tr.kept = kept{}
	}
}

// The tournament ends: it drops its clients and, unless it only stops, it
// is closed in the archive
func (tr *TournamentRoom) end(stop bool) {
	if !stop && tr.store.archive != nil {
		if err := tr.store.archive.CloseTournament(tr.code); err != nil {
			log.Printf("tournament %s: cannot close it: %v", tr.code, err)
		}
	}

	for c, active := range tr.clients {
		if active {
			close(c.send)
			tr.clients[c] = false
		}
	}

	close(tr.done)
}

// A bug in a handler must not take the tournament, or the server, down
func (tr *TournamentRoom) safely(what string, handle func()) {
	defer func() {
		if err := recover(); err != nil {
			log.Printf("tournament %s: panic handling %s: %v\n%s", tr.code, what, err, debug.Stack())
		}
	}()

	handle()
}

func (tr *TournamentRoom) dispatch(m *Message, c *Client) {
	switch m.Type {
	case GetStatus:
		tr.reply(c, &Message{Type: TournamentStatus})
	case JoinTournament:
		tr.onJoin(m, c)
	case LeaveTournament:
		tr.onLeave(c)
	case RemoveEntrant:
		tr.onRemove(m, c)
	case ChangeFormat:
		tr.onChangeFormat(m, c)
	case StartTournament:
		tr.onStart(c)
	default:
		log.Printf("tournament %s: cannot handle %s", tr.code, m.Type)
	}
}

func (tr *TournamentRoom) onConnect(c *Client) {
	tr.reply(c, &Message{Type: TournamentStatus})

	if _, plays := tr.t.EntrantOf(tournament.User(c.user)); plays && tr.connections(c.user) == 1 {
		tr.broadcastExcept(c, &Message{Type: PresenceChanged})
	}
}

func (tr *TournamentRoom) onDisconnect(c *Client) {
	if _, plays := tr.t.EntrantOf(tournament.User(c.user)); plays && tr.connections(c.user) == 0 {
		tr.broadcast(&Message{Type: PresenceChanged})
	}
}

func (tr *TournamentRoom) onJoin(m *Message, c *Client) {
	name, _ := m.stringParam("name")
	entrant, rejoined, err := tr.t.Join(tournament.User(c.user), name)

	if err != nil {
		tr.refuse(c, err)
		return
	}

	params := Params{"entrant": *entrant, "rejoined": rejoined}
	tr.broadcast(&Message{Type: EntrantJoined, Params: params})
}

func (tr *TournamentRoom) onLeave(c *Client) {
	entrant, err := tr.t.Leave(tournament.User(c.user))

	if err != nil {
		tr.refuse(c, err)
		return
	}

	tr.broadcast(&Message{Type: EntrantLeft, Params: Params{"entrant": *entrant, "removed": false}})
}

func (tr *TournamentRoom) onRemove(m *Message, c *Client) {
	id, ok := m.intParam("id")

	if !ok {
		tr.reply(c, errorMessage(CodeBadMessage, "id has to be the number of a player"))
		return
	}

	entrant, err := tr.t.Remove(tournament.User(c.user), id)

	if err != nil {
		tr.refuse(c, err)
		return
	}

	tr.broadcast(&Message{Type: EntrantLeft, Params: Params{"entrant": *entrant, "removed": true}})
}

func (tr *TournamentRoom) onChangeFormat(m *Message, c *Client) {
	var change tournament.FormatChange

	if _, present := m.Params["system"]; present {
		value, ok := m.stringParam("system")

		if !ok {
			tr.reply(c, errorMessage(CodeBadMessage, "system has to be SWISS, LEAGUE or KNOCKOUT"))
			return
		}

		system := tournament.System(value)
		change.System = &system
	}

	for name, field := range map[string]**int{"rounds": &change.Rounds, "maxPlayers": &change.MaxPlayers} {
		if _, present := m.Params[name]; present {
			value, ok := m.intParam(name)

			if !ok {
				tr.reply(c, errorMessage(CodeBadMessage, name+" has to be a number"))
				return
			}

			*field = &value
		}
	}

	if change == (tournament.FormatChange{}) {
		tr.reply(c, errorMessage(CodeBadMessage, "nothing to change: send system, rounds or maxPlayers"))
		return
	}

	format, err := tr.t.ChangeFormat(tournament.User(c.user), change)

	if err != nil {
		tr.refuse(c, err)
		return
	}

	tr.broadcast(&Message{Type: FormatChanged, Params: Params{"format": format}})
}

func (tr *TournamentRoom) onStart(c *Client) {
	progress, err := tr.t.Start(tournament.User(c.user))

	if err != nil {
		tr.refuse(c, err)
		return
	}

	tr.play(progress)
}

func (tr *TournamentRoom) onResult(result gameResult) {
	outcome := map[GameState]tournament.Result{
		Win1: tournament.WhiteWins, Win2: tournament.BlackWins, Draw: tournament.Drawn, BothLost: tournament.Nobody,
	}
	progress, err := tr.t.Record(result.round, result.table, outcome[result.state], result.forfeit)

	if err != nil {
		log.Printf("tournament %s: the result of round %d, table %d: %v", tr.code, result.round, result.table, err)
		return
	}

	params := Params{"round": result.round, "table": result.table, "result": outcome[result.state], "forfeit": result.forfeit}
	tr.broadcast(&Message{Type: GameResult, Params: params})
	tr.play(progress)
}

// Makes the rooms of the games that start, and tells everybody; or that the
// tournament is over
func (tr *TournamentRoom) play(progress tournament.Progress) {
	if len(progress.Started) > 0 {
		for _, g := range progress.Started {
			game, keeping := tr.newGame(*g)
			g.Room = string(tr.store.createGameRoom(game, keeping, tr.reporter(g.Round, g.Table)).Code())
		}

		tr.broadcast(&Message{Type: RoundStarted, Params: Params{"round": progress.Started[0].Round}})
	}

	if progress.Finished {
		params := Params{"champion": nil}

		if progress.Champion != nil {
			params["champion"] = *progress.Champion
		}

		tr.broadcast(&Message{Type: TournamentFinished, Params: params})
	}
}

// The game a room of the tournament plays, and how the room keeps it
func (tr *TournamentRoom) newGame(g tournament.Game) (*Game, *roomKeeping) {
	config := tr.t.Config()
	clock, henneth := config.Clocks.Rounds, config.HennethAnnun.Rounds

	if g.Round == 0 {
		clock, henneth = config.Clocks.Final, config.HennethAnnun.Final
	}

	game := NewFixedGame(
		GameConfig{Ambient: "TAVERN", Pieces: "WOOD", Size: 5, Clock: clock, HennethAnnun: henneth},
		tr.seat(g.White), tr.seat(g.Black), tr.store.readyTime,
	)

	return game, &roomKeeping{tournament: tr.code, round: g.Round, table: g.Table}
}

// Makes again the rooms of the games being played that the archive did not
// keep: the server stopped before they kept themselves. Only while the
// store brings things back, before the tournament runs
func (tr *TournamentRoom) remakeRooms() {
	status := tr.t.Status()
	games := []*tournament.Game{status.Final}

	for _, round := range status.Rounds {
		games = append(games, round.Games...)
	}

	for _, g := range games {
		if g == nil || g.Result != "" || g.Room == "" {
			continue
		}

		if _, there := tr.store.rooms[ID(g.Room)]; !there {
			game, keeping := tr.newGame(*g)
			tr.store.remakeGameRoom(ID(g.Room), game, keeping, tr.reporter(g.Round, g.Table))
		}
	}
}

// The seat of a player in a game of the tournament
func (tr *TournamentRoom) seat(id int) Seat {
	entrant, user, _ := tr.t.Player(id)
	return Seat{UserID: ID(user), Name: entrant.Name}
}

// Tells the client why the tournament refused its request
func (tr *TournamentRoom) refuse(c *Client, err error) {
	var refused *tournament.Error

	if errors.As(err, &refused) {
		tr.reply(c, errorMessage(ErrorCode(refused.Code), refused.Text))
		return
	}

	tr.reply(c, errorMessage(CodeBadMessage, err.Error()))
}

// The clients connected now with the user's cookie
func (tr *TournamentRoom) connections(user ID) int {
	count := 0

	for c := range tr.clients {
		if c.user == user {
			count++
		}
	}

	return count
}

// The status of the tournament, without what depends on the client
func (tr *TournamentRoom) view() TournamentView {
	view := TournamentView{Status: tr.t.Status(), Code: tr.code, Online: make([]int, 0)}

	for _, e := range view.Entrants {
		_, user, _ := tr.t.Player(e.ID)

		if tr.connections(ID(user)) > 0 {
			view.Online = append(view.Online, e.ID)
		}
	}

	return view
}

// The view for that client, with its player and whether it organizes
func (tr *TournamentRoom) viewFor(base TournamentView, c *Client) *TournamentView {
	view := base
	view.Organizer = tr.t.IsOrganizer(tournament.User(c.user))

	if e, ok := tr.t.EntrantOf(tournament.User(c.user)); ok {
		view.Me = e.ID
	}

	return &view
}

// Sends the message to the client, with the tournament as it sees it. Only
// errors go without it
func (tr *TournamentRoom) reply(c *Client, m *Message) {
	if !tr.clients[c] {
		return
	}

	if m.Type != Error {
		m.Tournament = tr.viewFor(tr.view(), c)
	}

	tr.send(c, m)
}

// Sends the message to every client but one, which can be nil, each with
// the tournament as it sees it
func (tr *TournamentRoom) broadcastExcept(except *Client, m *Message) {
	base := tr.view()

	for c, active := range tr.clients {
		if active && c != except {
			one := *m
			one.Tournament = tr.viewFor(base, c)
			tr.send(c, &one)
		}
	}
}

func (tr *TournamentRoom) broadcast(m *Message) {
	tr.broadcastExcept(nil, m)
}

func (tr *TournamentRoom) send(c *Client, m *Message) {
	data, err := m.format()

	if err != nil {
		log.Printf("tournament %s: %v", tr.code, err)
		return
	}

	select {
	case c.send <- data:
	default:
		log.Printf("tournament %s: dropping a client of user %s, too slow", tr.code, c.user)
		tr.clients[c] = false
		close(c.send)
	}
}
