package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"math"
	"os"
	"os/signal"
	"sync"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/nats-io/nats.go"
)

type TelemetryEvent struct {
	SourceService string  `json:"source_service"`
	MetricName    string  `json:"metric_name"`
	Value         float64 `json:"value"`
	Severity      string  `json:"severity"`
	ObservedAt    string  `json:"observed_at"`
}

var staticThresholds = map[string]float64{
	"latency_ms":     1500.0,
	"cpu_percent":    90.0,
	"memory_percent": 92.0,
	"error_rate":     5.0,
}

type Detector struct {
	mu      sync.Mutex
	windows map[string][]float64
}

func NewDetector() *Detector {
	return &Detector{windows: make(map[string][]float64)}
}

func (d *Detector) Evaluate(ev TelemetryEvent) (bool, float64, string) {
	d.mu.Lock()
	defer d.mu.Unlock()

	key := ev.SourceService + ":" + ev.MetricName
	hist := d.windows[key]

	mean := ev.Value
	if len(hist) > 0 {
		sum := 0.0
		for _, v := range hist {
			sum += v
		}
		mean = sum / float64(len(hist))
	}

	triggered := false
	rule := ""

	if thresh, ok := staticThresholds[ev.MetricName]; ok && ev.Value > thresh {
		triggered = true
		rule = "STATIC_THRESHOLD"
	} else if len(hist) >= 5 {
		variance := 0.0
		for _, v := range hist {
			diff := v - mean
			variance += diff * diff
		}
		std := math.Sqrt(variance / float64(len(hist)))
		if std > 0 && math.Abs(ev.Value-mean) > 2.5*std {
			triggered = true
			rule = "Z_SCORE_SPIKE"
		}
	}

	hist = append(hist, ev.Value)
	if len(hist) > 30 {
		hist = hist[len(hist)-30:]
	}
	d.windows[key] = hist

	return triggered, math.Round(mean*100) / 100, rule
}

func getEnv(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

func main() {
	natsURL := getEnv("NATS_URL", "nats://127.0.0.1:4222")
	pgURL := getEnv("POSTGRES_URL", "postgresql://polyglot_app:polyglot_dev_pass@127.0.0.1:5432/telemetry_nats_db?sslmode=disable")

	if len(os.Args) > 1 && os.Args[1] == "--healthcheck" {
		nc, err := nats.Connect(natsURL, nats.Timeout(2*time.Second))
		if err != nil {
			os.Exit(1)
		}
		defer nc.Close()
		js, err := nc.JetStream()
		if err != nil {
			os.Exit(1)
		}
		if _, err := js.StreamInfo("TELEMETRY"); err != nil {
			os.Exit(1)
		}
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		pool, err := pgxpool.New(ctx, pgURL)
		if err != nil {
			os.Exit(1)
		}
		defer pool.Close()
		if err := pool.Ping(ctx); err != nil {
			os.Exit(1)
		}
		fmt.Println("healthy")
		os.Exit(0)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	pool, err := pgxpool.New(ctx, pgURL)
	if err != nil {
		log.Fatalf("postgres connect failed: %v", err)
	}
	defer pool.Close()

	nc, err := nats.Connect(natsURL, nats.MaxReconnects(-1))
	if err != nil {
		log.Fatalf("nats connect failed: %v", err)
	}
	defer nc.Close()

	js, err := nc.JetStream()
	if err != nil {
		log.Fatalf("jetstream init failed: %v", err)
	}

	sub, err := js.PullSubscribe("telemetry.events.>", "anomaly-workers", nats.BindStream("TELEMETRY"))
	if err != nil {
		log.Fatalf("pull subscribe failed: %v", err)
	}

	detector := NewDetector()
	log.Println("telemetry-go-worker started (headless JetStream consumer, 0 open ports)")

	for {
		select {
		case <-ctx.Done():
			log.Println("shutting down telemetry-go-worker")
			return
		default:
		}

		msgs, err := sub.Fetch(25, nats.MaxWait(1*time.Second))
		if err != nil {
			if errors.Is(err, nats.ErrTimeout) || errors.Is(err, context.Canceled) {
				continue
			}
			log.Printf("fetch warning: %v", err)
			time.Sleep(500 * time.Millisecond)
			continue
		}

		for _, msg := range msgs {
			meta, err := msg.Metadata()
			if err != nil {
				_ = msg.Nak()
				continue
			}
			streamEventID := fmt.Sprintf("%s:%d", meta.Stream, meta.Sequence.Stream)

			var ev TelemetryEvent
			if err := json.Unmarshal(msg.Data, &ev); err != nil {
				log.Printf("malformed event %s: %v", streamEventID, err)
				_ = msg.Term()
				continue
			}

			isAnomaly, mean, rule := detector.Evaluate(ev)
			if isAnomaly {
				_, err := pool.Exec(ctx, `
					INSERT INTO alerts (stream_event_id, source_service, metric_name, observed_value, baseline_mean, rule_triggered)
					VALUES ($1, $2, $3, $4, $5, $6)
					ON CONFLICT (stream_event_id) DO NOTHING
				`, streamEventID, ev.SourceService, ev.MetricName, ev.Value, mean, rule)
				if err != nil {
					log.Printf("db insert failed for %s: %v", streamEventID, err)
					_ = msg.Nak()
					continue
				}
				log.Printf("alert recorded [%s] %s %s=%.2f (mean=%.2f, rule=%s)", streamEventID, ev.SourceService, ev.MetricName, ev.Value, mean, rule)
			}

			_ = msg.AckSync()
		}
	}
}
