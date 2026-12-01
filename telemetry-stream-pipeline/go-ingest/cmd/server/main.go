package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	"github.com/redis/go-redis/v9"
)

const streamKey = "telemetry:events"

type TelemetryEvent struct {
	SourceService string  `json:"source_service"`
	MetricName    string  `json:"metric_name"`
	Value         float64 `json:"value"`
	Severity      string  `json:"severity,omitempty"`
	ObservedAt    string  `json:"observed_at,omitempty"`
}

type BatchIngestRequest struct {
	Events []TelemetryEvent `json:"events"`
}

type App struct {
	rdb       *redis.Client
	appEnv    string
	startedAt time.Time
}

func envOrDefault(key, fallback string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return fallback
}

func runHealthcheck(host, port string) {
	if host == "0.0.0.0" {
		host = "127.0.0.1"
	}
	client := &http.Client{Timeout: 2 * time.Second}
	resp, err := client.Get(fmt.Sprintf("http://%s:%s/healthz", host, port))
	if err != nil || resp.StatusCode != http.StatusOK {
		os.Exit(1)
	}
	os.Exit(0)
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func main() {
	appHost := envOrDefault("APP_HOST", "127.0.0.1")
	appPort := envOrDefault("APP_PORT", "8090")

	for _, arg := range os.Args[1:] {
		if arg == "--healthcheck" {
			runHealthcheck(appHost, appPort)
		}
	}

	redisURL := envOrDefault("REDIS_URL", "redis://127.0.0.1:6379/0")
	opts, err := redis.ParseURL(redisURL)
	if err != nil {
		log.Fatalf("invalid REDIS_URL: %v", err)
	}
	opts.DialTimeout = 2 * time.Second
	opts.ReadTimeout = 2 * time.Second
	opts.WriteTimeout = 2 * time.Second

	rdb := redis.NewClient(opts)
	defer rdb.Close()

	app := &App{
		rdb:       rdb,
		appEnv:    envOrDefault("APP_ENV", "host-native"),
		startedAt: time.Now(),
	}

	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", app.handleHealthz)
	mux.HandleFunc("GET /readyz", app.handleReadyz)
	mux.HandleFunc("POST /api/v1/events", app.handleIngestEvents)

	addr := fmt.Sprintf("%s:%s", appHost, appPort)
	srv := &http.Server{
		Addr:              addr,
		Handler:           mux,
		ReadHeaderTimeout: 3 * time.Second,
		ReadTimeout:       5 * time.Second,
		WriteTimeout:      5 * time.Second,
	}

	go func() {
		log.Printf("telemetry-go-ingest listening on http://%s (env=%s)", addr, app.appEnv)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			log.Fatalf("http server error: %v", err)
		}
	}()

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = srv.Shutdown(ctx)
	log.Println("telemetry-go-ingest shutdown complete")
}

func (a *App) handleHealthz(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{
		"status":         "ok",
		"service":        "go-ingest",
		"env":            a.appEnv,
		"uptime_seconds": int(time.Since(a.startedAt).Seconds()),
	})
}

func (a *App) handleReadyz(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()

	if err := a.rdb.Ping(ctx).Err(); err != nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]any{
			"status": "not_ready",
			"error":  fmt.Sprintf("redis unreachable: %v", err),
		})
		return
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"status":  "ready",
		"service": "go-ingest",
	})
}

func (a *App) handleIngestEvents(w http.ResponseWriter, r *http.Request) {
	var raw json.RawMessage
	if err := json.NewDecoder(r.Body).Decode(&raw); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid JSON payload"})
		return
	}

	var events []TelemetryEvent
	var batch BatchIngestRequest
	if err := json.Unmarshal(raw, &batch); err == nil && len(batch.Events) > 0 {
		events = batch.Events
	} else {
		var single TelemetryEvent
		if err := json.Unmarshal(raw, &single); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "expected event object or {events: [...]}"})
			return
		}
		events = []TelemetryEvent{single}
	}

	nowUTC := time.Now().UTC().Format(time.RFC3339Nano)
	for i := range events {
		events[i].SourceService = strings.TrimSpace(events[i].SourceService)
		events[i].MetricName = strings.TrimSpace(events[i].MetricName)
		if events[i].SourceService == "" || events[i].MetricName == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{
				"error": "source_service and metric_name are required on every event",
			})
			return
		}
		if strings.TrimSpace(events[i].Severity) == "" {
			events[i].Severity = "INFO"
		}
		if strings.TrimSpace(events[i].ObservedAt) == "" {
			events[i].ObservedAt = nowUTC
		}
	}

	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()

	streamIDs := make([]string, 0, len(events))
	for _, ev := range events {
		id, err := a.rdb.XAdd(ctx, &redis.XAddArgs{
			Stream: streamKey,
			MaxLen: 10000,
			Approx: true,
			Values: map[string]any{
				"source_service": ev.SourceService,
				"metric_name":    ev.MetricName,
				"value":          fmt.Sprintf("%g", ev.Value),
				"severity":       ev.Severity,
				"observed_at":    ev.ObservedAt,
			},
		}).Result()
		if err != nil {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{
				"error": fmt.Sprintf("failed to enqueue event to redis stream: %v", err),
			})
			return
		}
		streamIDs = append(streamIDs, id)
	}

	writeJSON(w, http.StatusAccepted, map[string]any{
		"status":     "accepted",
		"stream":     streamKey,
		"enqueued":   len(streamIDs),
		"stream_ids": streamIDs,
	})
}
