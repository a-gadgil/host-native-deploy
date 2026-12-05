package com.payment.ledger;

import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.*;

@SpringBootApplication
@RestController
public class LedgerApplication {

    private final JdbcTemplate jdbc;
    private final StringRedisTemplate redis;
    private final Instant startedAt = Instant.now();

    public LedgerApplication(JdbcTemplate jdbc, StringRedisTemplate redis) {
        this.jdbc = jdbc;
        this.redis = redis;
    }

    public static void main(String[] args) {
        SpringApplication.run(LedgerApplication.class, args);
    }

    @GetMapping("/healthz")
    public Map<String, Object> healthz() {
        long up = Instant.now().getEpochSecond() - startedAt.getEpochSecond();
        return Map.of("status", "ok", "service", "java-ledger", "uptime", up);
    }

    @GetMapping("/readyz")
    public ResponseEntity<Map<String, Object>> readyz() {
        try {
            jdbc.queryForObject("SELECT 1", Integer.class);
            var conn = redis.getConnectionFactory().getConnection();
            if (!"PONG".equalsIgnoreCase(conn.ping())) {
                return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE)
                    .body(Map.of("status", "not_ready"));
            }
            return ResponseEntity.ok(Map.of("status", "ready", "service", "java-ledger"));
        } catch (Exception ex) {
            return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE)
                .body(Map.of("status", "not_ready", "error", ex.getMessage()));
        }
    }

    @GetMapping("/api/v1/orders/{extId}")
    public ResponseEntity<Map<String, Object>> getOrder(@PathVariable("extId") String extId) {
        String sql = "SELECT id, external_order_id, merchant_id, amount_cents, currency, status, failure_reason FROM orders WHERE external_order_id = ?";
        List<Map<String, Object>> rows = jdbc.queryForList(sql, extId);
        if (rows.isEmpty()) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND)
                .body(Map.of("error", "order_not_found", "id", extId));
        }
        Map<String, Object> order = rows.get(0);
        String eSql = "SELECT id, account_name, direction, amount_cents FROM ledger_entries WHERE order_id = ? ORDER BY direction ASC";
        var entries = jdbc.queryForList(eSql, order.get("id"));
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("order", order);
        out.put("ledger_entries", entries);
        return ResponseEntity.ok(out);
    }

    @GetMapping("/api/v1/ledger/balance")
    public Map<String, Object> getBalance(@RequestParam("merchant_id") String mId) {
        String sql = "SELECT COALESCE(SUM(amount_cents), 0) FROM ledger_entries WHERE account_name = ? AND direction = 'CREDIT'";
        Long dbVal = jdbc.queryForObject(sql, Long.class, "merchant_payable:" + mId);
        String raw = redis.opsForValue().get("balance:merchant:" + mId);
        long rVal = raw != null ? Long.parseLong(raw) : 0L;
        long pVal = dbVal != null ? dbVal : 0L;
        return Map.of("merchant_id", mId,
            "postgres_ledger_cents", pVal,
            "redis_cached_cents", rVal,
            "in_sync", pVal == rVal);
    }

    @PostMapping("/api/v1/reconcile")
    public Map<String, Object> reconcile(@RequestParam("merchant_id") String mId) {
        String sql = "SELECT COALESCE(SUM(amount_cents), 0) FROM ledger_entries WHERE account_name = ? AND direction = 'CREDIT'";
        Long dbVal = jdbc.queryForObject(sql, Long.class, "merchant_payable:" + mId);
        long pVal = dbVal != null ? dbVal : 0L;
        redis.opsForValue().set("balance:merchant:" + mId, String.valueOf(pVal));
        return Map.of("status", "reconciled", "merchant_id", mId, "authoritative_cents", pVal);
    }
}
