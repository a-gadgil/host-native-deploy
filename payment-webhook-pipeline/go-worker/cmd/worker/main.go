package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	amqp "github.com/rabbitmq/amqp091-go"
	"github.com/redis/go-redis/v9"
)

type PaymentWebhookEvent struct {
	EventID         string `json:"event_id"`
	IdempotencyKey  string `json:"idempotency_key"`
	ExternalOrderID string `json:"external_order_id"`
	MerchantID      string `json:"merchant_id"`
	AmountCents     int64  `json:"amount_cents"`
	Currency        string `json:"currency"`
	SimulateFailure bool   `json:"simulate_failure"`
	ReceivedAt      string `json:"received_at"`
}

func getEnv(k, fallback string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return fallback
}

func main() {
	pgURL := getEnv("POSTGRES_URL", "postgresql://polyglot_app:polyglot_dev_pass@127.0.0.1:5432/payment_ledger_db?sslmode=disable")
	redisURL := getEnv("REDIS_URL", "redis://127.0.0.1:6379")
	rabbitURL := getEnv("RABBITMQ_URL", "amqp://pay_worker:pay_dev_pass@127.0.0.1:5672/%2Fpayments")

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	pool, err := pgxpool.New(ctx, pgURL)
	if err != nil {
		log.Fatalf("postgres connect failed: %v", err)
	}
	defer pool.Close()

	rdbOpts, err := redis.ParseURL(redisURL)
	if err != nil {
		log.Fatalf("redis url parse failed: %v", err)
	}
	rdb := redis.NewClient(rdbOpts)
	defer rdb.Close()

	conn, err := amqp.Dial(rabbitURL)
	if err != nil {
		log.Fatalf("rabbitmq dial failed: %v", err)
	}
	defer conn.Close()

	ch, err := conn.Channel()
	if err != nil {
		log.Fatalf("rabbitmq channel failed: %v", err)
	}
	defer ch.Close()

	if err := ch.Qos(10, 0, false); err != nil {
		log.Fatalf("qos failed: %v", err)
	}

	msgs, err := ch.Consume("payments.process", "payment-go-worker", false, false, false, false, nil)
	if err != nil {
		log.Fatalf("consume failed: %v", err)
	}

	log.Println("payment-go-worker started (headless AMQP consumer, 0 open ports)")

	for {
		select {
		case <-ctx.Done():
			log.Println("shutting down payment-go-worker")
			return
		case d, ok := <-msgs:
			if !ok {
				log.Println("rabbitmq delivery channel closed")
				return
			}
			handleDelivery(ctx, pool, rdb, d)
		}
	}
}

func handleDelivery(ctx context.Context, pool *pgxpool.Pool, rdb *redis.Client, d amqp.Delivery) {
	var ev PaymentWebhookEvent
	if err := json.Unmarshal(d.Body, &ev); err != nil {
		log.Printf("malformed payload -> DLQ: %v", err)
		_ = d.Nack(false, false)
		return
	}

	lockKey := fmt.Sprintf("lock:order:%s", ev.ExternalOrderID)
	locked, err := rdb.SetNX(ctx, lockKey, ev.EventID, 5*time.Second).Result()
	if err != nil {
		log.Printf("redis lock error for %s: %v", ev.ExternalOrderID, err)
		_ = d.Nack(false, true)
		return
	}
	if !locked {
		log.Printf("order %s currently locked by another worker, requeueing", ev.ExternalOrderID)
		time.Sleep(100 * time.Millisecond)
		_ = d.Nack(false, true)
		return
	}
	defer rdb.Del(ctx, lockKey)

	if ev.SimulateFailure {
		_, _ = pool.Exec(ctx, `
			INSERT INTO orders (external_order_id, merchant_id, amount_cents, currency, status, failure_reason)
			VALUES ($1, $2, $3, $4, 'FAILED', 'simulated_processor_decline')
			ON CONFLICT (external_order_id) DO UPDATE
			SET status = 'FAILED', failure_reason = 'simulated_processor_decline', updated_at = NOW()
			WHERE orders.status <> 'SETTLED'
		`, ev.ExternalOrderID, ev.MerchantID, ev.AmountCents, ev.Currency)
		log.Printf("order %s declined -> routed to payments.dlq", ev.ExternalOrderID)
		_ = d.Nack(false, false)
		return
	}

	tx, err := pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		log.Printf("tx begin failed: %v", err)
		_ = d.Nack(false, true)
		return
	}
	defer tx.Rollback(ctx)

	var orderID string
	var status string
	err = tx.QueryRow(ctx, `
		INSERT INTO orders (external_order_id, merchant_id, amount_cents, currency, status)
		VALUES ($1, $2, $3, $4, 'PENDING')
		ON CONFLICT (external_order_id) DO UPDATE SET updated_at = NOW()
		RETURNING id, status
	`, ev.ExternalOrderID, ev.MerchantID, ev.AmountCents, ev.Currency).Scan(&orderID, &status)
	if err != nil {
		log.Printf("order upsert failed: %v", err)
		_ = d.Nack(false, true)
		return
	}

	if status == "SETTLED" {
		_ = tx.Commit(ctx)
		_ = d.Ack(false)
		return
	}

	_, err = tx.Exec(ctx, `
		INSERT INTO ledger_entries (order_id, account_name, direction, amount_cents)
		VALUES
			($1, 'customer_clearing', 'DEBIT', $2),
			($1, $3, 'CREDIT', $2)
		ON CONFLICT (order_id, account_name, direction) DO NOTHING
	`, orderID, ev.AmountCents, "merchant_payable:"+ev.MerchantID)
	if err != nil {
		log.Printf("ledger insert failed: %v", err)
		_ = d.Nack(false, true)
		return
	}

	_, err = tx.Exec(ctx, `
		UPDATE orders SET status = 'SETTLED', updated_at = NOW() WHERE id = $1
	`, orderID)
	if err != nil {
		log.Printf("order settle update failed: %v", err)
		_ = d.Nack(false, true)
		return
	}

	if err := tx.Commit(ctx); err != nil {
		log.Printf("tx commit failed: %v", err)
		_ = d.Nack(false, true)
		return
	}

	_ = rdb.IncrBy(ctx, fmt.Sprintf("balance:merchant:%s", ev.MerchantID), ev.AmountCents).Err()
	_ = d.Ack(false)
	log.Printf("settled order %s (merchant=%s, amount=%d %s)", ev.ExternalOrderID, ev.MerchantID, ev.AmountCents, ev.Currency)
}
