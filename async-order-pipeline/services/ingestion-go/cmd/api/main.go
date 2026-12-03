package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/redis/go-redis/v9"
)

type OrderRequest struct {
	OrderID string  `json:"order_id"`
	Item    string  `json:"item"`
	Amount  float64 `json:"amount"`
}

func main() {
	redisAddr := os.Getenv("REDIS_ADDR")
	if redisAddr == "" {
		redisAddr = "127.0.0.1:6379"
	}
	port := os.Getenv("PORT")
	if port == "" {
		port = "8080"
	}

	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()

	mux := http.NewServeMux()
	mux.HandleFunc("POST /orders", func(w http.ResponseWriter, r *http.Request) {
		var req OrderRequest
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil || req.OrderID == "" {
			http.Error(w, "invalid order payload", http.StatusBadRequest)
			return
		}

		msgID, err := rdb.XAdd(r.Context(), &redis.XAddArgs{
			Stream: "stream:orders",
			Values: map[string]interface{}{
				"order_id":   req.OrderID,
				"item":       req.Item,
				"amount":     fmt.Sprintf("%.2f", req.Amount),
				"created_at": time.Now().UTC().Format(time.RFC3339),
			},
		}).Result()
		if err != nil {
			log.Printf("redis XADD error: %v", err)
			http.Error(w, "broker unavailable", http.StatusServiceUnavailable)
			return
		}

		log.Printf("[INGESTION] Accepted order=%s stream_id=%s", req.OrderID, msgID)
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusAccepted)
		json.NewEncoder(w).Encode(map[string]string{
			"status":    "ACCEPTED",
			"order_id":  req.OrderID,
			"stream_id": msgID,
		})
	})

	srv := &http.Server{Addr: ":" + port, Handler: mux}

	go func() {
		log.Printf("[INGESTION] Listening on :%s (Redis: %s)", port, redisAddr)
		if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatalf("server error: %v", err)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop

	log.Println("[INGESTION] SIGTERM received, draining HTTP connections...")
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	_ = srv.Shutdown(ctx)
	log.Println("[INGESTION] Shutdown complete.")
}
