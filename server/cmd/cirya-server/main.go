package main

import (
	"flag"
	"fmt"
	"log"
	"net/http"
	"time"

	"cirya.me/server/api"
	"cirya.me/server/internal/app"
	"cirya.me/server/internal/archive"
)

var (
	port = flag.Int("p", 3333, "port to listen on")
	idle = flag.Duration("idle", time.Hour, "time a room can stay without clients before it ends")
	db   = flag.String("db", "cirya.db", "SQLite file that keeps the games and the tournaments; empty keeps nothing")
)

func main() {
	flag.Parse()
	addr := fmt.Sprintf("0.0.0.0:%d", *port)
	store := app.NewStore()

	if *db != "" {
		kept, err := archive.Open(*db)

		if err != nil {
			log.Fatal(err)
		}

		defer kept.Close()

		if store, err = app.OpenStore(kept); err != nil {
			log.Fatal(err)
		}

		log.Printf("keeping the games and the tournaments in %s", *db)
	}

	go store.EndIdleRoomsEvery(time.Minute, *idle)

	log.Printf("listening on %s", addr)
	log.Fatal(http.ListenAndServe(addr, api.New(store)))
}
