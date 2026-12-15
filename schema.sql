CREATE TABLE IF NOT EXISTS accounts (
    id              BIGSERIAL PRIMARY KEY,
    vpa             TEXT UNIQUE NOT NULL,
    balance_paise   BIGINT NOT NULL DEFAULT 0 CHECK (balance_paise >= 0),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS transactions (
    id                BIGSERIAL PRIMARY KEY,
    idempotency_key   UUID UNIQUE NOT NULL,
    sender_id         BIGINT NOT NULL REFERENCES accounts(id),
    receiver_id       BIGINT NOT NULL REFERENCES accounts(id),
    amount_paise      BIGINT NOT NULL CHECK (amount_paise > 0),
    status            TEXT NOT NULL DEFAULT 'COMPLETED',
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS ledger_entries (
    id              BIGSERIAL PRIMARY KEY,
    tx_id           BIGINT NOT NULL REFERENCES transactions(id),
    account_id      BIGINT NOT NULL REFERENCES accounts(id),
    delta_paise     BIGINT NOT NULL,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO accounts (vpa, balance_paise)
VALUES ('alice@payapp', 500000), ('bob@payapp', 100000)
ON CONFLICT (vpa) DO NOTHING;
