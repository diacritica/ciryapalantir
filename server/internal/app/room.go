package app

import (
	"log"
	"runtime/debug"
	"time"
)

const (
	// Messages waiting for a client before it is considered too slow and dropped
	sendBuffer = 256

	// Messages from the clients waiting for the room
	inboxSize = 256
)

// Client is a websocket connection. A user can have several (two tabs, a reconnection)
type Client struct {
	user ID
	send chan []byte
}

func NewClient(user ID) *Client {
	return &Client{user: user, send: make(chan []byte, sendBuffer)}
}

// Send gives the formatted messages for this client. It is closed when the
// room drops the client
func (c *Client) Send() <-chan []byte {
	return c.send
}

type envelope struct {
	client  *Client
	message *Message
}

// Room owns its clients and its game. Everything that touches them runs in
// the room goroutine, one message after the other, so no locks are needed.
// The room ends when the store finds it without clients for too long
type Room struct {
	code ID
	game *Game
	// False once the room has dropped the client, until it leaves
	clients map[*Client]bool
	// When the last client left, or when the room was made
	emptySince time.Time

	register   chan *Client
	unregister chan *Client
	inbox      chan envelope
	idle       chan idleQuery
	// Closed when the room ends
	done chan struct{}

	// Told once, from the room goroutine, how its game ended and whether it
	// was a forfeit. Only the games of a tournament have it
	report   func(state GameState, forfeit bool)
	reported bool

	// Where the room is kept, nil for nowhere
	archive Archive
	keeping *roomKeeping
}

// What a room needs to keep itself: the tournament it belongs to, if any,
// and what it last kept. Only used from the room goroutine
type roomKeeping struct {
	tournament   ID
	round, table int
	kept         kept
}

// A question to a room or a tournament: whether it has been idle since
// then, so that it ends. One that is told to stop ends anyway, as in a
// restart, and stays open in the archive
type idleQuery struct {
	since  time.Time
	stop   bool
	answer chan bool
}

// NewRoom makes a room that keeps nothing
func NewRoom(code ID) *Room {
	r := buildRoom(code, NewGame(), nil, nil, nil)
	go r.run()
	return r
}

// Makes a room. It runs once its goroutine starts
func buildRoom(code ID, game *Game, report func(GameState, bool), keeping *roomKeeping, archive Archive) *Room {
	if archive == nil {
		keeping = nil
	}

	return &Room{
		code:       code,
		game:       game,
		report:     report,
		archive:    archive,
		keeping:    keeping,
		clients:    make(map[*Client]bool),
		emptySince: time.Now(),
		register:   make(chan *Client),
		unregister: make(chan *Client),
		inbox:      make(chan envelope, inboxSize),
		idle:       make(chan idleQuery),
		done:       make(chan struct{}),
	}
}

func (r *Room) Code() ID {
	return r.code
}

// Join adds the client to the room, which answers with the status. Every
// Join needs a Leave when the connection ends. Join, Leave and Receive
// wait for the room to take them. False when the room has ended
func (r *Room) Join(c *Client) bool {
	select {
	case r.register <- c:
		return true
	case <-r.done:
		return false
	}
}

// Leave takes the client out of the room and closes it. Leaving twice is harmless
func (r *Room) Leave(c *Client) {
	select {
	case r.unregister <- c:
	case <-r.done:
	}
}

// Receive hands an action of the client to the room
func (r *Room) Receive(c *Client, m *Message) {
	select {
	case r.inbox <- envelope{client: c, message: m}:
	case <-r.done:
	}
}

// EndIfEmptySince ends the room when it has had no clients since then, and
// tells whether it did
func (r *Room) EndIfEmptySince(since time.Time) bool {
	return ask(r.idle, r.done, idleQuery{since: since})
}

// Ends the room as a restart would, with whoever is in it
func (r *Room) stop() {
	ask(r.idle, r.done, idleQuery{stop: true})
}

func ask(idle chan<- idleQuery, done <-chan struct{}, q idleQuery) bool {
	q.answer = make(chan bool, 1)

	select {
	case idle <- q:
		return <-q.answer
	case <-done:
		return true
	}
}

func (r *Room) run() {
	// Fires when the running clock of the game reaches 0, or the time to
	// accept a rematch or to get ready passes. A game of a tournament waits
	// for its players from the start, even if nobody ever comes
	r.settle()
	clock, timeout := r.arm(nil)

	for {
		select {
		case c := <-r.register:
			r.clients[c] = true
			r.safely("connect", func() { r.onConnect(c) })

		case q := <-r.idle:
			if q.stop || len(r.clients) == 0 && !r.emptySince.After(q.since) {
				r.end(q.stop)
				q.answer <- true
				return
			}

			q.answer <- false

		case c := <-r.unregister:
			active, known := r.clients[c]

			if known {
				if active {
					close(c.send)
				}

				delete(r.clients, c)
				r.safely("disconnect", func() { r.onDisconnect(c) })

				if len(r.clients) == 0 {
					r.emptySince = time.Now()
				}
			}

		case e := <-r.inbox:
			r.safely(string(e.message.Type), func() { r.dispatch(e.message, e.client) })

		case <-timeout:
			r.safely("clock", r.onTimeout)
		}

		r.settle()

		// Only a message or the clock change the game, but setting the timer
		// again after anything is simpler and cheap
		clock, timeout = r.arm(clock)
	}
}

// After whatever changed the game: tells the tournament once the game has
// ended, and keeps the room
func (r *Room) settle() {
	if r.report != nil && !r.reported && r.game.Finished() {
		r.reported = true
		r.safely("report", func() { r.report(r.game.State(), r.game.Forfeited()) })
	}

	r.safely("keep", r.keep)
}

// Keeps the room when its game changed. A room nobody has sat in yet is
// not worth keeping
func (r *Room) keep() {
	g := r.game

	if r.keeping == nil || !g.fixed && g.state == NotStarted && len(g.seats) == 0 {
		return
	}

	record := RoomRecord{
		Code: r.code, Tournament: r.keeping.tournament, Round: r.keeping.round, Table: r.keeping.table,
		Game: g.record(),
	}

	if !r.keeping.kept.changed(record) {
		return
	}

	if err := r.archive.SaveRoom(record); err != nil {
		log.Printf("room %s: cannot keep it: %v", r.code, err)
		r.keeping.kept = kept{}
	}
}

// The room ends: it drops its clients and, unless it only stops, it is
// closed in the archive
func (r *Room) end(stop bool) {
	if !stop && r.keeping != nil {
		if err := r.archive.CloseRoom(r.code); err != nil {
			log.Printf("room %s: cannot close it: %v", r.code, err)
		}
	}

	for c, active := range r.clients {
		if active {
			close(c.send)
			r.clients[c] = false
		}
	}

	close(r.done)
}

// Stops the timer there was and sets one for whatever of the game ends
// first, if anything has to
func (r *Room) arm(previous *time.Timer) (*time.Timer, <-chan time.Time) {
	if previous != nil {
		previous.Stop()
	}

	left, running := r.game.TimeLeft()

	if rematch, open := r.game.RematchLeft(); open && (!running || rematch < left) {
		left, running = rematch, true
	}

	if ready, waiting := r.game.ReadyLeft(); waiting && (!running || ready < left) {
		left, running = ready, true
	}

	if !running {
		return nil, nil
	}

	clock := time.NewTimer(left)
	return clock, clock.C
}

// A bug in a handler must not take the room, or the server, down
func (r *Room) safely(what string, handle func()) {
	defer func() {
		if err := recover(); err != nil {
			log.Printf("room %s: panic handling %s: %v\n%s", r.code, what, err, debug.Stack())
		}
	}()

	handle()
}

// Stops sending to a client that cannot keep up. Its connection then ends
// and it leaves the room as any other client
func (r *Room) drop(c *Client) {
	r.clients[c] = false
	close(c.send)
}

func (r *Room) deliver(c *Client, data []byte) {
	select {
	case c.send <- data:
	default:
		log.Printf("room %s: dropping a client of user %s, too slow", r.code, c.user)
		r.drop(c)
	}
}

// Sends a message only to the given client
func (r *Room) reply(c *Client, m *Message) {
	if !r.clients[c] {
		return
	}

	data, err := m.format()

	if err != nil {
		log.Printf("room %s: %v", r.code, err)
		return
	}

	r.deliver(c, data)
}

// Sends a message to every client in the room except the given one, which can be nil
func (r *Room) broadcastExcept(except *Client, m *Message) {
	data, err := m.format()

	if err != nil {
		log.Printf("room %s: %v", r.code, err)
		return
	}

	for c, active := range r.clients {
		if active && c != except {
			r.deliver(c, data)
		}
	}
}

func (r *Room) broadcast(m *Message) {
	r.broadcastExcept(nil, m)
}
