// A player for trying the game alone: it sits in a room and, on every turn
// of its seat, places a flat cirya on the first empty square, which is
// always legal. Start the server, create a room in the game and run:
//
//	go run ./cmd/cirya-bot -room KM7Q2X
//
// With -moves it plays those turns first, in order, for scripted games:
//
//	go run ./cmd/cirya-bot -room KM7Q2X -moves b1,Ta4,e5
//
// With -rematch it accepts the rematch when the game ends, once, and plays
// the new game in the other seat.
//
// With -tournament, up to eight bots enter a tournament in its lobby and
// play every game they get until it is over:
//
//	go run ./cmd/cirya-bot -tournament Q7XK2M -bots 8
package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"os"
	"os/signal"
	"strings"
	"sync"
	"time"

	"cirya.me/server/internal/bot"
)

// The most bots a tournament gets from one run
const maxBots = 8

// The names of the bots in a tournament, in the order they come
var names = []string{"faro", "bruma", "garza", "duna", "ventisca", "brisa", "cierzo", "rocío"}

var (
	server     = flag.String("server", "127.0.0.1:3333", "host:port of the server")
	room       = flag.String("room", "", "code of the room")
	tournament = flag.String("tournament", "", "code of a tournament to play, instead of a room")
	bots       = flag.Int("bots", 1, fmt.Sprintf("bots that enter the tournament, at most %d", maxBots))
	seat       = flag.Int("seat", 2, "seat to take, 1 (white) or 2 (black)")
	name       = flag.String("name", "Bot", "name shown to the other player")
	moves      = flag.String("moves", "", "turns to play first, separated by commas")
	delay      = flag.Duration("delay", 0, "time to think before every turn")
	rematch    = flag.Bool("rematch", false, "accept a rematch when the game ends, once")
)

func main() {
	flag.Parse()
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()

	switch {
	case *tournament != "":
		playTournament(ctx)
	case *room != "":
		playRoom(ctx)
	default:
		log.Fatal("the code of the room or of the tournament is missing: -room CODE or -tournament CODE")
	}
}

func playRoom(ctx context.Context) {
	user, err := bot.NewUser(ctx, *server)

	if err != nil {
		log.Fatal(err)
	}

	options := bot.Options{
		Name:    *name,
		Moves:   strings.FieldsFunc(*moves, func(r rune) bool { return r == ',' }),
		Delay:   *delay,
		Rematch: *rematch,
		Logf:    log.Printf,
	}

	if err := bot.PlayGame(ctx, *server, user, *room, *seat, options); err != nil {
		log.Fatal(err)
	}
}

// Each bot with its own user, all at once, as players who come one by one
func playTournament(ctx context.Context) {
	count := min(max(*bots, 1), maxBots)
	var wg sync.WaitGroup

	for i := 0; i < count; i++ {
		wg.Add(1)

		go func(name string) {
			defer wg.Done()
			user, err := bot.NewUser(ctx, *server)

			if err != nil {
				log.Printf("%s: %v", name, err)
				return
			}

			options := bot.Options{Name: name, Delay: *delay, Logf: log.Printf}
			champion, err := bot.PlayTournament(ctx, *server, user, *tournament, options)

			if err != nil {
				log.Printf("%s: %v", name, err)
				return
			}

			log.Printf("%s: the tournament is over, won by player %d", name, champion)
		}(names[i])

		time.Sleep(*delay)
	}

	wg.Wait()
}
