package api

import (
	"log"
	"net/http"
	"time"

	"cirya.me/server/internal/app"
	"github.com/gorilla/mux"
	"github.com/gorilla/websocket"
)

const (
	// Time allowed to write a message to the client
	writeWait = 10 * time.Second

	// Time allowed without hearing from the client, pongs included
	pongWait = 60 * time.Second

	// Pings are sent with this period, which has to be less than pongWait
	pingPeriod = pongWait * 9 / 10

	maxMessageSize = 4096
)

var upgrader = websocket.Upgrader{
	CheckOrigin: func(r *http.Request) bool { return true },
}

// What a websocket connects to: a room or a tournament
type channel interface {
	Join(*app.Client) bool
	Leave(*app.Client)
	Receive(*app.Client, *app.Message)
}

// Connects the user of the cookie to a room made with PUT /rooms
func (s *server) roomSocket(w http.ResponseWriter, r *http.Request) {
	room, ok := s.store.Room(app.ID(mux.Vars(r)["code"]))

	if !ok {
		connectTo(w, r, nil, nil, "there is no room with that code")
		return
	}

	connectTo(w, r, room, app.ParseMessage, "")
}

// Connects the user of the cookie to a tournament made with PUT /tournaments
func (s *server) tournamentSocket(w http.ResponseWriter, r *http.Request) {
	t, ok := s.store.Tournament(app.ID(mux.Vars(r)["code"]))

	if !ok {
		connectTo(w, r, nil, nil, "there is no tournament with that code")
		return
	}

	connectTo(w, r, t, app.ParseTournamentMessage, "")
}

// Opens the websocket to the channel, or answers with an error when there
// is none or the user has no cookie
func connectTo(w http.ResponseWriter, r *http.Request, ch channel, parse func([]byte) (*app.Message, error), missing string) {
	user, ok := userOf(r)

	if !ok {
		http.Error(w, "the cirya-user cookie is missing", http.StatusForbidden)
		return
	}

	if ch == nil {
		http.Error(w, missing, http.StatusNotFound)
		return
	}

	conn, err := upgrader.Upgrade(w, r, nil)

	if err != nil {
		log.Print("websocket upgrade: ", err)
		return
	}

	client := app.NewClient(user)

	// It ended just now, for lack of clients
	if !ch.Join(client) {
		conn.Close()
		return
	}

	go writeMessages(conn, client)
	readMessages(conn, ch, parse, client)
}

// Hands every message of the client to the channel until the connection ends
func readMessages(conn *websocket.Conn, room channel, parse func([]byte) (*app.Message, error), client *app.Client) {
	defer func() {
		room.Leave(client)
		conn.Close()
	}()

	conn.SetReadLimit(maxMessageSize)
	conn.SetReadDeadline(time.Now().Add(pongWait))
	conn.SetPongHandler(func(string) error {
		return conn.SetReadDeadline(time.Now().Add(pongWait))
	})

	for {
		_, data, err := conn.ReadMessage()

		if err != nil {
			return
		}

		conn.SetReadDeadline(time.Now().Add(pongWait))
		message, err := parse(data)

		if err != nil {
			log.Print("ignoring a message: ", err)
			continue
		}

		room.Receive(client, message)
	}
}

// Sends the messages of the room to the client and keeps the connection
// alive. Ends when the room drops the client or the connection fails
func writeMessages(conn *websocket.Conn, client *app.Client) {
	ticker := time.NewTicker(pingPeriod)

	defer func() {
		ticker.Stop()
		conn.Close()
	}()

	for {
		select {
		case data, ok := <-client.Send():
			conn.SetWriteDeadline(time.Now().Add(writeWait))

			if !ok {
				conn.WriteMessage(websocket.CloseMessage, []byte{})
				return
			}

			if err := conn.WriteMessage(websocket.TextMessage, data); err != nil {
				return
			}

		case <-ticker.C:
			conn.SetWriteDeadline(time.Now().Add(writeWait))

			if err := conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		}
	}
}
