package com.telemetry.ingest;

import com.fasterxml.jackson.annotation.JsonProperty;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import io.nats.client.Connection;
import io.nats.client.JetStream;
import io.nats.client.JetStreamApiException;
import io.nats.client.JetStreamManagement;
import io.nats.client.Nats;
import io.nats.client.Options;
import io.nats.client.api.PublishAck;
import io.nats.client.api.StorageType;
import io.nats.client.api.StreamConfiguration;
import jakarta.annotation.PostConstruct;
import jakarta.annotation.PreDestroy;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

@SpringBootApplication
@RestController
public class IngestApplication {

    private static final String STREAM_NAME = "TELEMETRY";
    private static final String SUBJECT_WILDCARD = "telemetry.events.>";

    private final ObjectMapper objectMapper;
    private final Instant startedAt = Instant.now();

    @Value("${NATS_URL:nats://127.0.0.1:4222}")
    private String natsUrl;

    @Value("${APP_ENV:host-native}")
    private String appEnv;

    private Connection natsConnection;
    private JetStream jetStream;

    public IngestApplication(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    public static void main(String[] args) {
        SpringApplication.run(IngestApplication.class, args);
    }

    @PostConstruct
    public void initNats() throws Exception {
        Options options = new Options.Builder()
                .server(natsUrl)
                .connectionTimeout(Duration.ofSeconds(3))
                .maxReconnects(-1)
                .build();
        this.natsConnection = Nats.connect(options);
        JetStreamManagement jsm = natsConnection.jetStreamManagement();
        StreamConfiguration streamConfig = StreamConfiguration.builder()
                .name(STREAM_NAME)
                .subjects(SUBJECT_WILDCARD)
                .storageType(StorageType.File)
                .maxMessages(10000L)
                .build();
        try {
            jsm.getStreamInfo(STREAM_NAME);
            jsm.updateStream(streamConfig);
        } catch (JetStreamApiException e) {
            jsm.addStream(streamConfig);
        }
        this.jetStream = natsConnection.jetStream();
    }

    @PreDestroy
    public void closeNats() {
        if (natsConnection != null) {
            try {
                natsConnection.close();
            } catch (InterruptedException ignored) {
                Thread.currentThread().interrupt();
            }
        }
    }

    public static class TelemetryEvent {
        @JsonProperty("source_service")
        public String sourceService;

        @JsonProperty("metric_name")
        public String metricName;

        @JsonProperty("value")
        public Double value;

        @JsonProperty("severity")
        public String severity;

        @JsonProperty("observed_at")
        public String observedAt;
    }

    @GetMapping("/healthz")
    public Map<String, Object> healthz() {
        Map<String, Object> res = new LinkedHashMap<>();
        res.put("status", "ok");
        res.put("service", "java-ingest");
        res.put("env", appEnv);
        res.put("uptime_seconds", Duration.between(startedAt, Instant.now()).toSeconds());
        return res;
    }

    @GetMapping("/readyz")
    public ResponseEntity<?> readyz() {
        if (natsConnection == null || natsConnection.getStatus() != Connection.Status.CONNECTED) {
            return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE)
                    .body(Map.of("status", "not_ready", "error", "nats disconnected"));
        }
        return ResponseEntity.ok(Map.of("status", "ready", "service", "java-ingest"));
    }

    @PostMapping("/api/v1/events")
    public ResponseEntity<?> ingest(@RequestBody JsonNode root) {
        List<TelemetryEvent> events = new ArrayList<>();
        try {
            if (root != null && root.has("events") && root.get("events").isArray()) {
                for (JsonNode item : root.get("events")) {
                    events.add(objectMapper.treeToValue(item, TelemetryEvent.class));
                }
            } else if (root != null && root.isObject()) {
                events.add(objectMapper.treeToValue(root, TelemetryEvent.class));
            } else {
                return ResponseEntity.badRequest()
                        .body(Map.of("error", "expected event object or {events: [...]}"));
            }
        } catch (Exception e) {
            return ResponseEntity.badRequest()
                    .body(Map.of("error", "invalid JSON payload: " + e.getMessage()));
        }

        if (events.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("error", "events list cannot be empty"));
        }

        String nowIso = Instant.now().toString();
        List<String> streamIds = new ArrayList<>(events.size());

        try {
            for (TelemetryEvent raw : events) {
                String svc = raw.sourceService == null ? "" : raw.sourceService.trim();
                String metric = raw.metricName == null ? "" : raw.metricName.trim();
                if (svc.isEmpty() || metric.isEmpty() || raw.value == null) {
                    return ResponseEntity.badRequest()
                            .body(Map.of("error", "source_service, metric_name, and value are required"));
                }
                TelemetryEvent normalized = new TelemetryEvent();
                normalized.sourceService = svc;
                normalized.metricName = metric;
                normalized.value = raw.value;
                normalized.severity = (raw.severity == null || raw.severity.isBlank())
                        ? "INFO"
                        : raw.severity.trim().toUpperCase();
                normalized.observedAt = (raw.observedAt == null || raw.observedAt.isBlank())
                        ? nowIso
                        : raw.observedAt.trim();

                String subject = "telemetry.events." + svc.replaceAll("[^a-zA-Z0-9_-]", "_");
                byte[] payload = objectMapper.writeValueAsString(normalized).getBytes(StandardCharsets.UTF_8);

                PublishAck ack = jetStream.publish(subject, payload);
                streamIds.add(ack.getStream() + ":" + ack.getSeqno());
            }
        } catch (Exception e) {
            return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE)
                    .body(Map.of("error", "failed to publish to NATS JetStream: " + e.getMessage()));
        }

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("status", "accepted");
        body.put("stream", STREAM_NAME);
        body.put("enqueued", streamIds.size());
        body.put("stream_ids", streamIds);
        return ResponseEntity.status(HttpStatus.ACCEPTED).body(body);
    }
}
