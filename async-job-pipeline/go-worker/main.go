package main

import (
	"context"
	"fmt"
	"log"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	"github.com/redis/go-redis/v9"
)

func main() {
	url := os.Getenv("REDIS_URL")
	if url == "" {
		url = "redis://127.0.0.1:6379"
	}
	opt, err := redis.ParseURL(url)
	if err != nil {
		log.Fatal(err)
	}
	rdb := redis.NewClient(opt)
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	stream, group, consumer := "jobs:stream", "workers", "go-worker-1"
	if err := rdb.XGroupCreateMkStream(ctx, stream, group, "0").Err(); err != nil && !strings.Contains(err.Error(), "BUSYGROUP") {
		log.Fatal(err)
	}
	log.Printf("listening on stream=%s group=%s", stream, group)

	for ctx.Err() == nil {
		res, err := rdb.XReadGroup(ctx, &redis.XReadGroupArgs{
			Group: group, Consumer: consumer, Streams: []string{stream, ">"}, Count: 1, Block: 2 * time.Second,
		}).Result()
		if err != nil {
			if err != redis.Nil && err != context.Canceled {
				log.Printf("xreadgroup: %v", err)
				time.Sleep(time.Second)
			}
			continue
		}
		for _, s := range res {
			for _, m := range s.Messages {
				id := fmt.Sprint(m.Values["job_id"])
				payload := fmt.Sprint(m.Values["payload"])
				fail := fmt.Sprint(m.Values["simulate_fail"]) == "1"
				rdb.HSet(ctx, "job:"+id, "status", "PROCESSING")
				time.Sleep(150 * time.Millisecond)
				if fail {
					rdb.HSet(ctx, "job:"+id, "status", "FAILED", "error", "simulated_error")
				} else {
					rdb.HSet(ctx, "job:"+id, "status", "COMPLETED", "result", strings.ToUpper(payload))
				}
				rdb.XAck(ctx, stream, group, m.ID)
				log.Printf("processed job=%s fail=%v", id, fail)
			}
		}
	}
}
