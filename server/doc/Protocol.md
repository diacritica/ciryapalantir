# REST API

## Rooms

### PUT /users

**Response**

```json
{ "id": "K7M2Q9XZ4HR8T3WA" }
```

When the request has no `cirya-user` cookie a new user is created and the response sets the cookie
(path `/`, one year) with the same id. The cookie identifies the user in the websocket.

### PUT /rooms

Creates a room with a new code. Every game is a 5x5 board; the clock and the rules are chosen in the room with **ChangeConfig**.

**Response**

```json
{ "id": "KM7Q2X" }
```

Codes have 6 characters from `ABCDEFGHJKMNPQRSTUVWXYZ23456789` (no 0/O or 1/I/L).

### GET /check

Answers `OK` while the server is up.

## Tournaments

### PUT /tournaments

Creates a tournament in its lobby, organized by the user of the `cirya-user` cookie (`403` without it). The body is
what does not change once it is made; the format is chosen later, in the lobby, with **ChangeFormat**.

```json
{
    "name": "Torneo de Invierno",
    "organizer": "nauta",
    "clocks": { "rounds": 300, "final": 420 },
    "hennethAnnun": { "rounds": false, "final": true }
}
```

* `name` and `organizer`: at most 32 characters each. The organizer is the name shown; who organizes does not play.
* `clocks`: seconds for each player, in the games of the rounds and in the final: 180, 300, 420, 600 or 900.
* `hennethAnnun`: the rule in the games of the rounds and in the final.

A body that is not valid, has fields it does not know or is longer than 4096 bytes gets `400 Bad Request`.

**Response**

```json
{ "id": "Q7XK2M" }
```

The code is shared with the players, who follow the tournament in its websocket, `ws://IP:PORT/tournaments/{code}`.

### PUT /tournaments/{code}/image

The image of the tournament, from its organizer (`403` for anyone else, `404` when the tournament is not live). The
body is the file, a PNG or a JPEG of at most 1024×1024 pixels and 2 MiB; anything else gets `400`. The server keeps
its pixels as a PNG, and a new image replaces the one there was. The game is to send it at 512×512. **Response**: `204`.

### GET /tournaments/{code}/image

The image, a PNG, or `404` when the tournament has none. It stays once the tournament is over.

## Archive

The server keeps every room where someone sat and every tournament, with every move, in a SQLite file
(`cirya-server -db`, `cirya.db` by default; `-db ""` keeps nothing, and then everything here answers `404`). When the
server restarts, what had not ended comes back as it was: the lobbies, the rounds, the games halfway. The clock that
was running counts again from the restart, the players of a game of a tournament that had not started have the whole
minute again to get ready, and a rematch that was offered is no longer offered. A room or a tournament ends, as
before, after a while without clients; it does not come back, but it can still be seen here.

The users (the cookies) never come out of the server: the players are given by name.

### GET /archive/tournaments

The tournaments kept, from the last made.

```json
[
    {
        "code": "Q7XK2M",
        "name": "Torneo de Invierno",
        "organizer": "nauta",
        "created": "2026-12-19T18:04:05.123Z",
        "state": "FINISHED",
        "players": 6,
        "champion": "garza",
        "image": true
    }
]
```

`champion` is missing until there is one.

### GET /archive/tournaments/{code}

The tournament as the `tournament` of its websocket (`state`, `config`, `format`, `entrants`, `rounds`, `standings`,
`final`, `champion`), with `code`, `image` and every game played or being played, as **GET /archive/games**
gives them. The `room` of each game of `rounds` and `final` is the `code` of its game. `404` when there is no such
tournament.

### GET /archive/games/{code}

A game by the code of its room, `404` when there is none.

```json
{
    "code": "KM7Q2X",
    "tournament": "Q7XK2M",
    "round": 2,
    "table": 1,
    "config": { "ambient": "TAVERN", "pieces": "WOOD", "size": 5, "clock": 300, "hennethAnnun": false, "tak": false },
    "players": { "1": { "name": "garza", "color": "white", "ready": true }, "2": { "name": "duna", "color": "black", "ready": true } },
    "state": "WIN_1",
    "moves": ["a1", "e5", "c3"],
    "winCondition": "LONDI"
}
```

`tournament`, `round` and `table` are only there for a game of a tournament (`round` 0 is the final). `state` and
`winCondition` are those of **GameFinished**; a game that has not ended has its turn as `state` and no
`winCondition`. `forfeited`, `true`, is there when the game of a tournament was not played because a player, or both,
did not get ready. The moves are in the notation of **SubmitTurn**, white first.

# WEBSOCKET API

After a room has been created the user can join the WS to send actions and receive notifications related to that room.

The URL to connect will be:

```
ws://IP:PORT/rooms/{code}
```

The `cirya-user` cookie has to be sent. A code that no room has gets `404 Not Found`.
A room ends when it has had no clients for an hour (`-idle` of the server), and its code is free again.

The server sends a ping every 54 seconds and closes connections that do not answer (or send anything) for 60 seconds.
A client that does not read its messages fast enough is disconnected.

The general format to send actions notifications

```json
{
    "type": "ActionType",
    "params": { ... }
}

```

## Actions

Connect and Disconnect, in brackets, are not messages: the server does them when the websocket opens and closes.
Messages from the client with any type that is not an action are ignored.

### (Connect)

Done when you connect to the server. The server will send you back a notification of `Status` with the current state of the room.

=> Will send back a **StatusResponse** to the User
=> Will send a **UserJoined** to the other users

### (Disconnect)

=> Will send a **UserLeft** to the other users

Players keep their seat: they can connect again with the same cookie and keep playing.

### GetStatus

```json
{
    "type": "GetStatus"
}
```
=> Will send back a **StatusResponse** to the User

### ChangeConfig

```json
{
    "type": "ChangeConfig",
    "params": {
        "clock": 300,
        "hennethAnnun": true,
        "tak": false
    }
}
```
=> Will send a **ConfigChanged** to every user

Any param can be left out, and then it does not change; at least one has to come (**Error** `BAD_MESSAGE`).
* `clock`: seconds for each player, one of 0 (no clock), 180, 300 (the default), 600 or 900 (**Error** `BAD_MESSAGE`).
* `hennethAnnun`: true or false. Each hallacirya only goes into play in one turn, the 16th of black and the 17th of white,
  which are the turns 32 and 33 of the game; in any other one, placing it is an **InvalidTurn**. The player should play it
  in that turn unless that loses the game, but only the player can judge it, so the server does not ask for it. Only on
  the 5x5 board (**Error** `BAD_MESSAGE`).
* `tak`: true or false (the default). The variant T4K: no limit to the height of a nossë, almost as in Tak. Without it, a
  square holds at most as many stones as the board is wide, and a hallacirya on top: a full nossë is like a tampa, and a
  turn that would drop more on it is an **InvalidTurn**.

The configuration is chosen before the game, so the second player always sees the game it is going to play: anyone can
change it while nobody sits, then only the one player sitting, and nobody once both sit (**Error** `CONFIG_LOCKED`) or the
game has started (**Error** `GAME_STARTED`). A refused change leaves all of it as it was.

The clock is described with **GameFinished** and the status.

### JoinGame

```json
{
    "type": "JoinGame",
    "params": {
        "player": 1,
        "color": "white",
        "name": "Anarion"
    }
}
```
=> Will send a "**PlayerJoined**" to every user

`player` has to be 1 or 2. The seat belongs to the user who takes it: nobody else can take it,
get ready or play with it (**Error** `SEAT_TAKEN`). The same user can take both seats.

When the game has started, the owner of the seat gets a **StatusResponse** back (reconnection).
Other users get **Error** `GAME_STARTED` or `SEAT_TAKEN`.

### LeaveGame

```json
{
    "type": "LeaveGame",
    "params": {
        "player": 1
    }
}
```
=> Will send a "**PlayerLeft**" to every user

Only the owner of the seat, and only before the game starts (**Error** `NOT_YOUR_SEAT`, `GAME_STARTED`).

### SetReady

```json
{
    "type": "SetReady",
    "params": {
        "player": 1,
        "ready": false
    }
}
```
=> Will send a "**ReadyChanged**" to every user
=> If both players are ready, will send a **StartGame** to every user

Only the owner of the seat, and only before the game starts (**Error** `NOT_YOUR_SEAT`, `GAME_STARTED`).
`ready` has to be true or false (**Error** `BAD_MESSAGE`).

### SubmitTurn

```json
{
    "type": "SubmitTurn",
    "params": {
        "player": 1,
        "turn": 20,
        "move": "3a2>12"
    }
}
```

=> Will calculate the game status and send either "**Turn**" or "**GameFinished**" to every user
=> If the move is not valid the user will receive an "**InvalidTurn**" **notification**

Before checking the move, the user receives an **Error** when:

* the game has not started or is over: `GAME_NOT_STARTED`, `GAME_FINISHED`
* the user does not own the seat in `player`: `NOT_YOUR_SEAT`
* it is the turn of the other player: `NOT_YOUR_TURN`
* `turn` is not the current turn: `STALE_TURN`


### Rematch

```json
{
    "type": "Rematch",
    "params": {
        "player": 1,
        "accept": true
    }
}
```
=> Will send a **RematchChanged** to every user, or a **StartGame** when it is the second yes

When a game ends, however it ends, each player is offered another one, with the colours swapped. Only the owner of the
seat answers (**Error** `NOT_YOUR_SEAT`), and only while the offer is open (**Error** `NO_REMATCH`): from the end of the
game for 30 seconds, until one of them says no. `accept` has to be true or false (**Error** `BAD_MESSAGE`).
* One no is enough, whatever the other one said or even after a yes: the offer is over for both (`DECLINED`).
* When 30 seconds pass without both saying yes it is over too (`EXPIRED`), and the server sends it on its own.
* When both say yes the players swap their seats and colours (the user in seat 1 takes seat 2 and the other way round),
  and a new game starts at once with the same configuration, from turn 1. **StartGame** comes with `"rematch": true`.

Nobody leaves the room when there is no rematch: the finished game stays there to look at. Every game that ends offers
it again.

### Resign

```json
{
    "type": "Resign",
    "params": {
        "player": 1
    }
}
```
=> Will send a **GameFinished** to every user, with `winCondition` `RESIGN`

The player gives up and the other one wins. It is a game lost like any other: in a tournament it counts as a defeat,
`forfeit` false. It can be sent at any moment of a game that has started and has not ended, whoever's turn it is, with
clock or without (**Error** `GAME_NOT_STARTED`, `GAME_FINISHED`). Only the owner of the seat resigns (**Error**
`NOT_YOUR_SEAT`). The clocks stop where they were. When the clock of the player had already run out, the game is lost on
time instead (`TIME`). As after any game, a rematch is offered outside tournaments.

## Notifications

### Error

Only sent to the user whose request could not be done. Nothing changes in the room.

```json
{
    "type": "Error",
    "params": {
        "code": "NOT_YOUR_TURN",
        "message": "it is not your turn"
    }
}
```

Codes: `BAD_MESSAGE`, `SEAT_TAKEN`, `NOT_YOUR_SEAT`, `NOT_YOUR_TURN`, `STALE_TURN`,
`GAME_NOT_STARTED`, `GAME_STARTED`, `GAME_FINISHED`, `CONFIG_LOCKED`, `NO_REMATCH`, `TOURNAMENT_GAME`.

### InvalidTurn

The move does not follow the rules. The turn does not change and the player can send another move.

```json
{
    "type": "InvalidTurn",
    "params": {
        "error": "cannot drop on c3: only a lone hallacirya goes over a tampa"
    }
}
```

### StatusResponse

```json
{
    "type": "StatusResponse",
    "status": {
        "config": { "ambient": "TAVERN", "pieces": "WOOD", "size": 5, "clock": 300, "hennethAnnun": false },
        "players": {
            "1": { "name": "Name1", "color": "white", "ready": true },
            "2": { "name": "Name2", "color": "black", "ready": true }
        },
        "state": "TURN_1",
        "turn": 21,
        "currentPlayer": 1,
        "moves": [ "a5", "e5", "3a2>12", ... ],
        "board": {
            "1": {
                "a": ["C1", "C2", "T1"]
            },
            "3": {
                "d": ["H1"]
            }
        },
        "fleets": {
            "1": { "ciryar": 12, "hallaciryar": 0 },
            "2": { "ciryar": 13, "hallaciryar": 1 }
        },
        "clocks": { "1": 254300, "2": 187020 },
        "clockRunning": 1,
        "rematch": { "state": "OPEN", "accepted": [2], "left": 21000 }
    }
}
```

`players` only has the seats taken and is left out when there are none.
`turn`, `currentPlayer`, `moves`, `board` and `fleets` only come once the game has started; empty squares are left out of `board`.
When the game is over `currentPlayer` is 0.
`clocks` (milliseconds left to each player, at the moment the message is sent) and `clockRunning` (the player whose clock
runs, 0 when none does) only come once a game with clock has started. No clock runs during the openings: the clock of
player 1 starts when player 2 has played turn 2, and from then on each clock runs from the end of the turn of the other
player until the server takes the move of its own player. A refused move does not stop it, nor does a lost connection,
and no time is added after a turn. The clients count down on their own and correct it with every message.
`rematch` only comes once a game is over: `state` is `OPEN`, `DECLINED` or `EXPIRED`, `accepted` the players who said
yes, and `left` the milliseconds to answer while it is open.

### ConfigChanged

The whole configuration, after a **ChangeConfig**.

```json
{
    "type": "ConfigChanged",
    "params": {
        "config": { "ambient": "TAVERN", "pieces": "WOOD", "size": 5, "clock": 600, "hennethAnnun": true }
    }
}
```

### UserJoined

```json
{
    "type": "UserJoined",
    "params": {
        "username": "alan-turing"
    }
}
```

### UserLeft

```json
{
    "type": "UserLeft",
    "params": {
        "username": "alan-turing"
    }
}
```

### PlayerJoined

```json
{
    "type": "PlayerJoined",
    "params": {
        "name": "Alan Turing",
        "player": 1,
        "color": "white"
    }
}
```

### PlayerLeft

```json
{
    "type": "PlayerLeft",
    "params": {
        "player": 1
    }
}
```

### ReadyChanged

```json
{
    "type": "ReadyChanged",
    "params": {
        "player": 1,
        "ready": true
    }
}
```
### StartGame

```json
{
    "type": "StartGame",
    "params": {
        "nextPlayer": 1,
        "nextTurn": 1
    },
    "status": { ... }
}
```

After a rematch it comes with `"rematch": true`: the players have swapped their seats, so each client takes the other one.

### RematchChanged

```json
{
    "type": "RematchChanged",
    "params": {
        "state": "OPEN",
        "accepted": [1],
        "left": 24000
    },
    "status": { ... }
}
```

Sent to every user when a player answers the offer of a rematch, and when its time passes. See **Rematch**.

### Turn

```json
{
    "type": "Turn",
    "params": {
        "player": 2,
        "turn": 10,
        "move": "3a2>12",
        "nextPlayer": 1,
        "nextTurn": 11
    },
    "status": { ... }
}
```

### GameFinished

```json
{
    "type": "GameFinished",
    "params": {
        "result": "WIN_1",
        "winCondition": "LONDI",
        "turn": 10
    },
    "status": { ... }
}
```

* `result`: `WIN_1`, `WIN_2`, `DRAW`, or `BOTH_LOST` in a game of a tournament.
* `winCondition`:
  * `LONDI`: a player joined two opposite sides of the board with orthogonally adjacent squares topped by
    their ciryar or hallaciryar (tampar do not count). If a move completes both londi, the player who moved wins.
  * `FLAT`: the board is full or a player has placed the whole fleet. Wins the player with more squares
    topped by a flat cirya (tampar, hallaciryar and empty squares do not count). Same count: `DRAW`.
  * `TIME`: the clock of the loser reached 0, however the board was. The server sends it on its own when the clock runs
    out, or instead of the **Turn** of a move that came too late, which is not played. `turn` is then the turn that was
    not played, and the last of `moves` is not a move that ended the game.
  * `RESIGN`: the loser gave up with **Resign**. `turn` is the turn that was being played, which was not played.
  * `FORFEIT`: a game of a tournament that the loser, or both, did not get ready for in time. It was never played:
    there is no board, and `turn` is 0.

# TOURNAMENT WEBSOCKET

```
ws://IP:PORT/tournaments/{code}
```

The `cirya-user` cookie has to be sent; a code that no tournament has gets `404 Not Found`. The organizer, the players
and whoever wants to look connect here. A tournament ends when it has had no clients and no game has ended for an hour.

Every notification but **Error** carries `tournament`: the whole tournament as that client sees it, see
**TournamentStatus**. Notifications only say what happened; the client redraws from `tournament`.

The games are played in rooms, with the protocol above: when a round starts each game has its `room`, and its two
players connect to `ws://IP:PORT/rooms/{room}`. Their seats are already theirs, white in seat 1 and black in seat 2:
they send **SetReady** (and **JoinGame** with their seat, which changes nothing) and the game starts when both are
ready. Nobody else can sit, the configuration cannot change and there is no rematch (`TOURNAMENT_GAME`). Anyone can
connect to watch.

From the moment the room is made, its players have **one minute** to be ready; `status.readyLeft` has the
milliseconds left while they wait. When it runs out the game ends without being played and everybody in the room gets
**GameFinished** with `winCondition` `FORFEIT`: whoever was ready wins (`WIN_1` or `WIN_2`), and when neither was, both
lose (`BOTH_LOST`). A **SetReady** after that gets `GAME_FINISHED`.

## Tournament actions

### GetStatus

=> Will send back a **TournamentStatus** to the User

### JoinTournament

Enters the user in the lobby, with a name of at most 32 characters. Joining again only changes the name.

```json
{ "type": "JoinTournament", "params": { "name": "faro" } }
```

=> Will send an **EntrantJoined** to everybody

Refused with `TOURNAMENT_STARTED`, `TOURNAMENT_FULL`, `ORGANIZER_DOES_NOT_PLAY` or `BAD_MESSAGE`.

### LeaveTournament

Takes the user out of the lobby. => Will send an **EntrantLeft** to everybody

### RemoveEntrant

Only the organizer, in the lobby: takes a player out by its number.

```json
{ "type": "RemoveEntrant", "params": { "id": 3 } }
```

=> Will send an **EntrantLeft** to everybody

### ChangeFormat

Only the organizer, in the lobby. Any of the params:

```json
{ "type": "ChangeFormat", "params": { "system": "SWISS", "rounds": 4, "maxPlayers": 16 } }
```

* `system`: how the rounds before the final are paired.
  * `SWISS`: players with the same points who have not met yet; with odd players, the last who has not rested rests,
    which counts as a win. Recommended rounds: the halvings from the players to one (7 players, 3 rounds).
  * `LEAGUE`: everybody plays everybody, `n - 1` rounds with even players and `n` with odd ones, where each one
    rests once, which gives nothing.
  * `KNOCKOUT`: by seed (the order they came in), so the two best can only meet in the final; when the players are not
    a power of two the best seeds skip the first round. Rounds: the halvings minus one, until two are left.
* `rounds`: only for `SWISS`, from 1 to `maxPlayers - 1`; `0` goes back to the recommended ones. When it starts, it
  never has more rounds than players minus one.
* `maxPlayers`: 4, 8, 16, 32 or 64, never below the players already in. 16 by default, with `SWISS`.

=> Will send a **FormatChanged** to everybody

### StartTournament

Only the organizer, with at least 4 players. The players are the ones in the lobby, and the first round starts.

=> Will send a **RoundStarted** to everybody

## Tournament notifications

### TournamentStatus

```json
{
    "type": "TournamentStatus",
    "tournament": {
        "code": "Q7XK2M",
        "state": "ROUNDS",
        "config": { "name": "Torneo de Invierno", "organizer": "nauta", "clocks": { ... }, "hennethAnnun": { ... } },
        "format": { "system": "SWISS", "rounds": 3, "maxPlayers": 8 },
        "entrants": [ { "id": 1, "name": "faro" }, { "id": 2, "name": "bruma" }, ... ],
        "online": [1, 2],
        "me": 2,
        "organizer": false,
        "rounds": [
            {
                "number": 1,
                "games": [ { "round": 1, "table": 1, "white": 1, "black": 2, "result": "WHITE", "room": "KM7Q2X" }, ... ],
                "byes": [7]
            }
        ],
        "standings": [ { "id": 1, "name": "faro", "points": 2, "tiebreak": 0, "played": 1 }, ... ],
        "final": { "round": 0, "table": 1, "white": 1, "black": 4, "result": "", "room": "P3ZQ8M" },
        "champion": 1
    }
}
```

* `state`: `LOBBY` → `ROUNDS` → `FINAL` → `FINISHED`.
* `format.rounds`: in the lobby, the rounds it would have with the players there are.
* `me`: the number of the client's player, `0` when it does not play. `organizer`: whether the client organizes.
* `online`: the players with a client connected to the tournament now.
* `result`: `""` while it is played, `WHITE`, `BLACK`, `DRAW`, or `NOBODY` when neither player got ready and both
  lost. A draw goes to black in a knockout and in the final. `forfeit` is there, `true`, when the game was not played
  because the loser, or both, never got ready: a win by forfeit is a win, and `NOBODY` gives no points to either.
* `standings`: by points, then by tiebreak (Buchholz: the points of the opponents), then by seed.
  Only the rounds count. In `SWISS` a win is 2 points, a draw 1 and a loss 0; in `LEAGUE` a win is 1 and a draw ½.
* `final`: once the rounds are over, the first two of the standings (the two left, in a knockout), and the first plays
  white. `champion`: the number of its winner, missing when nobody won it. A knockout where only one player is left
  has that one as champion without a final, and one where nobody is left ends without champion. A player of a knockout
  whose next opponent lost without playing goes on without playing either (it is in `byes`).

### EntrantJoined, EntrantLeft

`params`: `entrant` (`{ "id", "name" }`), and `rejoined` (only a new name) or `removed` (by the organizer).

### PresenceChanged

A player connected to the tournament for the first time, or lost its last connection: see `online`.

### FormatChanged

`params`: `format`.

### RoundStarted

`params`: `round`, its number, or `0` for the final. Its games, with their rooms, are in `tournament`.

### GameResult

`params`: `round`, `table`, `result` and `forfeit` of a game that has ended.

### TournamentFinished

`params`: `champion` (`{ "id", "name" }`), or `null` when nobody won the final.

### Error

As in a room. Codes of a tournament: `BAD_MESSAGE`, `TOURNAMENT_STARTED`, `TOURNAMENT_FULL`,
`ORGANIZER_DOES_NOT_PLAY`, `NOT_THE_ORGANIZER`, `NOT_ENTERED`, `TOO_FEW_PLAYERS`.

## Rules checked by the server

* **Opening:** in turns 1 and 2 each player places a flat cirya **of the opponent** (taken from the opponent's fleet).
  Only a plain placement is allowed, like `a5`.
* **Fleets:** 5x5: 21 ciryar + 1 hallacirya; 6x6: 30 + 2; 7x7: 40 + 2. Tampar come from the ciryar.
  What is left is sent in `status.fleets`: `{ "1": { "ciryar": 15, "hallaciryar": 1 }, "2": { ... } }`.
* **Moves:** at most as many stones as the board size, and the drops have to add up to the stones taken.
* **Height of a nossë:** a square holds at most as many stones as the board size, and a hallacirya on top (not with the
  variant T4K, see **ChangeConfig**).
* **Tampar:** a player has at most as many tampar standing on the board as the board size; a tampa flattened by a
  hallacirya no longer counts. One more is an **InvalidTurn**.

## Normal game flow

1. A user creates a room (`PUT /rooms`) and shares its code. Everybody connects to the websocket of the room:
   each one gets a **StatusResponse** and the others a **UserJoined**.
2. Before sitting, or while alone in a seat, a user can choose the clock and the rules with **ChangeConfig**, and
   everybody gets **ConfigChanged**.
3. Two users take the seats with **JoinGame** (players 1 and 2) and everybody gets **PlayerJoined**.
4. Both send **SetReady**. When the second one is ready everybody gets **StartGame**, and it is the turn of player 1.
5. The player whose turn it is sends **SubmitTurn**. Everybody gets **Turn** with the move and who plays next.
   A move against the rules gets **InvalidTurn** and the same player tries again.
6. When a move ends the game everybody gets **GameFinished** instead of **Turn**.
7. Each player may answer the offer of a rematch with **Rematch**. With two yes in 30 seconds everybody gets
   **StartGame** for a new game with the seats swapped, and it goes on from step 5; otherwise **RematchChanged** says
   there will be none.

## Board representation

A game board is a square grid where the corner bottom/left is "a1". The opposite corner depends on the board size. For a board of 5x5 it is e5 and for 7x7 it is g7.

Inside a square there is a list of "stones". The first index represents the stone at the **bottom** of the stack. 

The board is keyed first by rank ("1".."9") and then by file ("a".."i"): `board["1"]["a"]` is the square a1.

The format of every stone is "TYPE+PLAYER" where Type is: C (Cirya), T (Tampa), H (Hallacirya). So for example the previous examples:

["C1", "C2", "T1"] is a stack where the stone at the bottom is a Cirya belonging to player 1, then another Cirya for player 2 and finally a Tampa for player 1.

When there is no entry for a row/column it means it's an empty position (so equivalent to []).

## Game states

* NOT_STARTED: Status given to the game when it's first initialized. Will change once both players are ready
* TURN_1/TURN_2: Turn for the player 1/2 will reject movements given by the other player
* WIN_1/WIN_2: Game finished won by the player 1/2
* DRAW: Game finished with a draw
* BOTH_LOST: Game of a tournament that neither player got ready for

#### Examples

**Blank, no users joined**

```json
{
    "type": "StatusResponse",
    "status": {
        "config": { ... },
        "state": "NOT_STARTED"
    }
}
```

**First player joined, select to play as Player 2 using white**

```json
{
    "type": "StatusResponse",
    "status": {
        "config": { ... },
        "players": {
            "2": { "name": "Name2", "color": "white", "ready": false }
        },
        "state": "NOT_STARTED"
    }
}
```

**Both players joined and ready. Waiting for the first move**

```json
{
    "type": "StatusResponse",
    "status": {
        "config": { ... },
        "players": {
            "1": { "name": "Name1", "color": "white", "ready": true },
            "2": { "name": "Name2", "color": "black", "ready": true }
        },
        "state": "TURN_1",
        "turn": 1,
        "currentPlayer": 1,
        "fleets": { "1": { "ciryar": 21, "hallaciryar": 1 }, "2": { "ciryar": 21, "hallaciryar": 1 } }
    }
}
```
