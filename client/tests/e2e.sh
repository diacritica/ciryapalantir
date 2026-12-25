#!/bin/sh
# Whole online games on this computer: the Go server, the bot playing black,
# a headless client playing white through the game scene and a spectator
# coming in through the menu. Another game ends when white resigns, a
# scripted one breaks a nossë and ends by Londë, another is configured in the
# menu first, another reaches the turns of the hallaciryar with the Henneth
# Annûn rule, two more end with the offer of a rematch, accepted and refused,
# two people with a client each start one with a single Comenzar, and in the
# last ones two bots of the client play each other. Between them,
# the lobby of a tournament, for its organizer and for a player, a player who
# gets ready for its first game, and one who loses its game in the middle and
# comes back to it with the code of the tournament. Set GODOT to the Godot 4.8
# binary.

cd "$(dirname "$0")/../.." || exit 1
GODOT=${GODOT:-godot}
PORT=${PORT:-3399}
BIN=$(mktemp -d)
status=0

(cd server && go build -o "$BIN/server" ./cmd/cirya-server && go build -o "$BIN/bot" ./cmd/cirya-bot) || exit 1
"$BIN/server" -p "$PORT" -db "$BIN/cirya.db" > "$BIN/server.log" 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null; rm -rf "$BIN"' EXIT
sleep 1

# A room as the game makes it, by its code
new_room() {
    curl -s -X PUT "http://127.0.0.1:$PORT/rooms" | sed 's/.*"id":"\([^"]*\)".*/\1/'
}

ROOM=$(new_room)

"$BIN/bot" -server "127.0.0.1:$PORT" -room "$ROOM" > "$BIN/bot.log" 2>&1 &

for script in e2e_player e2e_spectator; do
    output=$("$GODOT" --headless --path client -s "tests/$script.gd" -- --server="127.0.0.1:$PORT" --profile="$script" --room="$ROOM" 2>&1) || status=1
    echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
    echo "$output" | grep -q "SCRIPT ERROR" && status=1
done

# White gives up in the middle of a game
ROOM=$(new_room)
"$BIN/bot" -server "127.0.0.1:$PORT" -room "$ROOM" -delay 200ms > "$BIN/bot-resign.log" 2>&1 &
output=$("$GODOT" --headless --path client -s tests/e2e_resign.gd -- --server="127.0.0.1:$PORT" --profile=e2e_resign --room="$ROOM" 2>&1) || status=1
echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
echo "$output" | grep -q "SCRIPT ERROR" && status=1

# A tournament made from the menu, with the bots of the client, a knockout
# followed to its champion, and another one made here that a player enters
# with its code
output=$("$GODOT" --headless --path client -s tests/e2e_tournament.gd -- --server="127.0.0.1:$PORT" --profile=e2e_organizer 2>&1) || status=1
echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
echo "$output" | grep -q "SCRIPT ERROR" && status=1
output=$("$GODOT" --headless --path client -s tests/e2e_tournament.gd -- --server="127.0.0.1:$PORT" --profile=e2e_organizer --knockout 2>&1) || status=1
echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
echo "$output" | grep -q "SCRIPT ERROR" && status=1
curl -s -c "$BIN/cookies" -X PUT "http://127.0.0.1:$PORT/users" > /dev/null
CODE=$(curl -s -b "$BIN/cookies" -X PUT "http://127.0.0.1:$PORT/tournaments" \
    -d '{"name": "E2E", "organizer": "e2e", "clocks": {"rounds": 300, "final": 420}, "hennethAnnun": {"rounds": false, "final": false}}' |
    sed 's/.*"id":"\([^"]*\)".*/\1/')
output=$("$GODOT" --headless --path client -s tests/e2e_tournament.gd -- --server="127.0.0.1:$PORT" --profile=e2e_entrant --code="$CODE" 2>&1) || status=1
echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
echo "$output" | grep -q "SCRIPT ERROR" && status=1

# A player gets ready for the first game of a tournament: an organizer
# starts it in the background once the player and three bots are in. The bots
# think a while, so that the player sees the end of its game before the
# second round
rm -f "$BIN/code"
"$GODOT" --headless --path client -s tests/e2e_ready.gd -- --server="127.0.0.1:$PORT" --profile=e2e_host --code-file="$BIN/code" --players=4 > "$BIN/host.log" 2>&1 &
HOST=$!
for i in $(seq 60); do [ -s "$BIN/code" ] && break; sleep 0.5; done
"$BIN/bot" -server "127.0.0.1:$PORT" -tournament "$(cat "$BIN/code")" -bots 3 -delay 200ms > "$BIN/bot-tournament.log" 2>&1 &
output=$("$GODOT" --headless --path client -s tests/e2e_ready.gd -- --server="127.0.0.1:$PORT" --profile=e2e_ready --code="$(cat "$BIN/code")" 2>&1) || status=1
echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
echo "$output" | grep -q "SCRIPT ERROR" && status=1
wait $HOST || status=1
grep -E "FAIL|SCRIPT ERROR|e2e" "$BIN/host.log"
grep -q "SCRIPT ERROR" "$BIN/host.log" && status=1

# A player loses its game in the middle, as when the window closes, and comes
# back with the code of the tournament, to the same game
rm -f "$BIN/code"
"$GODOT" --headless --path client -s tests/e2e_ready.gd -- --server="127.0.0.1:$PORT" --profile=e2e_host_return --code-file="$BIN/code" --players=4 --name="Torneo de Invierno del Palantir" > "$BIN/host-return.log" 2>&1 &
HOST=$!
for i in $(seq 60); do [ -s "$BIN/code" ] && break; sleep 0.5; done
"$BIN/bot" -server "127.0.0.1:$PORT" -tournament "$(cat "$BIN/code")" -bots 3 -delay 200ms > "$BIN/bot-return.log" 2>&1 &
for part in first second; do
    output=$("$GODOT" --headless --path client -s tests/e2e_return.gd -- --server="127.0.0.1:$PORT" --profile=e2e_return --part=$part --code="$(cat "$BIN/code")" --state-file="$BIN/return.json" 2>&1) || status=1
    echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
    echo "$output" | grep -q "SCRIPT ERROR" && status=1
done
wait $HOST || status=1
grep -E "FAIL|SCRIPT ERROR|e2e" "$BIN/host-return.log"
grep -q "SCRIPT ERROR" "$BIN/host-return.log" && status=1

# The turns of black for the scripted game are in tests/e2e_nosse.gd
ROOM=$(new_room)
MOVES=$(sed -n 's/^const BLACK = "\(.*\)"$/\1/p' client/tests/e2e_nosse.gd)
"$BIN/bot" -server "127.0.0.1:$PORT" -room "$ROOM" -moves "$MOVES" > "$BIN/bot-nosse.log" 2>&1 &
output=$("$GODOT" --headless --path client -s tests/e2e_nosse.gd -- --server="127.0.0.1:$PORT" --profile=e2e_nosse --room="$ROOM" 2>&1) || status=1
echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
echo "$output" | grep -q "SCRIPT ERROR" && status=1

# The clock and the rule chosen in the menu, locked once the bot sits
ROOM=$(new_room)
output=$("$GODOT" --headless --path client -s tests/e2e_config.gd -- --server="127.0.0.1:$PORT" --profile=e2e_config --room="$ROOM" --bot="$BIN/bot" 2>&1) || status=1
echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
echo "$output" | grep -q "SCRIPT ERROR" && status=1

# The Henneth Annûn rule up to the turns of the hallaciryar, against a bot started by the test
ROOM=$(new_room)
output=$("$GODOT" --headless --path client -s tests/e2e_henneth.gd -- --server="127.0.0.1:$PORT" --profile=e2e_henneth --room="$ROOM" --bot="$BIN/bot" 2>&1) || status=1
echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
echo "$output" | grep -q "SCRIPT ERROR" && status=1

# The rematch at the end of a game, accepted and refused
for answer in yes no; do
    ROOM=$(new_room)
    output=$("$GODOT" --headless --path client -s tests/e2e_rematch.gd -- --server="127.0.0.1:$PORT" --profile=e2e_rematch_$answer --room="$ROOM" --bot="$BIN/bot" --answer=$answer 2>&1) || status=1
    echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
    echo "$output" | grep -q "SCRIPT ERROR" && status=1
done

# A game against the bot of the client, started from the menu
ROOM=$(new_room)
output=$("$GODOT" --headless --path client -s tests/e2e_local_bot.gd -- --server="127.0.0.1:$PORT" --profile=e2e_local_bot --room="$ROOM" 2>&1) || status=1
echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
echo "$output" | grep -q "SCRIPT ERROR" && status=1

# Two people in a room, each with its own client: one Comenzar starts the game for both
ROOM=$(new_room)
for seat in 1 2; do
    "$GODOT" --headless --path client -s tests/e2e_two_players.gd -- --server="127.0.0.1:$PORT" --profile=e2e_two_players_$seat --room="$ROOM" --seat=$seat > "$BIN/two-players-$seat.log" 2>&1 &
    eval "TWO_$seat=\$!"
done
for seat in 1 2; do
    eval "wait \$TWO_$seat" || status=1
    grep -E "FAIL|SCRIPT ERROR|e2e" "$BIN/two-players-$seat.log"
    grep -q "SCRIPT ERROR" "$BIN/two-players-$seat.log" && status=1
done

# Two bots of the client play each other through the server, with the usual rules and with T4K and Henneth Annûn
for rules in usual t4k; do
    ROOM=$(new_room)
    output=$("$GODOT" --headless --path client -s tests/e2e_bots.gd -- --server="127.0.0.1:$PORT" --profile=e2e_bots_$rules --room="$ROOM" --rules=$rules 2>&1) || status=1
    echo "$output" | grep -E "FAIL|SCRIPT ERROR|e2e"
    echo "$output" | grep -q "SCRIPT ERROR" && status=1
done

echo "--- bots"
tail -n 2 "$BIN/bot.log" "$BIN/bot-nosse.log"
grep -i "panic\|race" "$BIN/server.log" && status=1
exit $status
