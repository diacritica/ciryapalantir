// Package app runs the rooms: the clients connected to each one, the
// messages of the protocol and the state of the game.
package app

import (
	"encoding/json"
	"fmt"
)

// Message is what travels on the websocket, in both directions, as JSON.
// doc/Protocol.md describes every type and its params
type Message struct {
	Type   MessageType `json:"type,omitempty"`
	Params Params      `json:"params,omitempty"`
	Status *GameStatus `json:"status,omitempty"`
	// In the messages of a tournament, the tournament as the client sees it
	Tournament *TournamentView `json:"tournament,omitempty"`
}

type Params map[string]any

type MessageType string

// Actions, sent by the clients
const (
	GetStatus    MessageType = "GetStatus"
	ChangeConfig MessageType = "ChangeConfig"
	JoinGame     MessageType = "JoinGame"
	LeaveGame    MessageType = "LeaveGame"
	SetReady     MessageType = "SetReady"
	SubmitTurn   MessageType = "SubmitTurn"
	Rematch      MessageType = "Rematch"
	Resign       MessageType = "Resign"
)

// Notifications, sent by the server
const (
	StatusResponse MessageType = "StatusResponse"
	UserJoined     MessageType = "UserJoined"
	UserLeft       MessageType = "UserLeft"
	ConfigChanged  MessageType = "ConfigChanged"
	PlayerJoined   MessageType = "PlayerJoined"
	PlayerLeft     MessageType = "PlayerLeft"
	ReadyChanged   MessageType = "ReadyChanged"
	StartGame      MessageType = "StartGame"
	Turn           MessageType = "Turn"
	GameFinished   MessageType = "GameFinished"
	RematchChanged MessageType = "RematchChanged"
	InvalidTurn    MessageType = "InvalidTurn"
	Error          MessageType = "Error"
)

// Actions of the clients of a tournament, which also send GetStatus
const (
	JoinTournament  MessageType = "JoinTournament"
	LeaveTournament MessageType = "LeaveTournament"
	RemoveEntrant   MessageType = "RemoveEntrant"
	ChangeFormat    MessageType = "ChangeFormat"
	StartTournament MessageType = "StartTournament"
)

// Notifications of a tournament, which also sends Error
const (
	TournamentStatus   MessageType = "TournamentStatus"
	EntrantJoined      MessageType = "EntrantJoined"
	EntrantLeft        MessageType = "EntrantLeft"
	PresenceChanged    MessageType = "PresenceChanged"
	FormatChanged      MessageType = "FormatChanged"
	RoundStarted       MessageType = "RoundStarted"
	GameResult         MessageType = "GameResult"
	TournamentFinished MessageType = "TournamentFinished"
)

var actions = map[MessageType]bool{
	GetStatus: true, ChangeConfig: true, JoinGame: true, LeaveGame: true, SetReady: true, SubmitTurn: true, Rematch: true, Resign: true,
}

var tournamentActions = map[MessageType]bool{
	GetStatus: true, JoinTournament: true, LeaveTournament: true, RemoveEntrant: true, ChangeFormat: true, StartTournament: true,
}

// ParseMessage reads an action sent by a client of a room
func ParseMessage(data []byte) (*Message, error) {
	return parseAction(data, actions)
}

// ParseTournamentMessage reads an action sent by a client of a tournament
func ParseTournamentMessage(data []byte) (*Message, error) {
	return parseAction(data, tournamentActions)
}

func parseAction(data []byte, allowed map[MessageType]bool) (*Message, error) {
	var m Message

	if err := json.Unmarshal(data, &m); err != nil {
		return nil, err
	}

	if !allowed[m.Type] {
		return nil, fmt.Errorf("%q is not an action here", m.Type)
	}

	return &m, nil
}

func (m *Message) format() ([]byte, error) {
	return json.Marshal(m)
}

// The params getters give the zero value, and false, when the param is
// missing or has another type

func (m *Message) stringParam(name string) (string, bool) {
	value, ok := m.Params[name].(string)
	return value, ok
}

// JSON numbers arrive as float64
func (m *Message) intParam(name string) (int, bool) {
	value, ok := m.Params[name].(float64)
	return int(value), ok
}

func (m *Message) boolParam(name string) (bool, bool) {
	value, ok := m.Params[name].(bool)
	return value, ok
}
