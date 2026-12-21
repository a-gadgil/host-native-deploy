CREATE ROLE order_app WITH LOGIN PASSWORD 'change_me_local';
CREATE DATABASE orders_db OWNER order_app;

\c orders_db
CREATE TABLE orders (
    id          BIGSERIAL PRIMARY KEY,
    item        TEXT NOT NULL,
    status      TEXT NOT NULL DEFAULT 'PENDING',
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_orders_status ON orders (status) WHERE status = 'PENDING';
GRANT ALL PRIVILEGES ON TABLE orders TO order_app;
GRANT USAGE, SELECT ON SEQUENCE orders_id_seq TO order_app;
