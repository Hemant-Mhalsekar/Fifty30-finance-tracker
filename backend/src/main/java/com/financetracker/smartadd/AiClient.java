package com.financetracker.smartadd;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import com.financetracker.ratelimit.RateLimitExceededException;
import com.financetracker.ratelimit.RateLimiter;

import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * An OpenAI-style chat API: NVIDIA's API catalog by default (NVIDIA_API_KEY, AI_BASE_URL, AI_MODEL),
 * the same setup as CodeAtlas. Several models are tried in turn, so a busy or retired one is
 * skipped. Without a key it is off and Smart add works without it. Logs never hold the text sent
 * or the answer, only the model and the HTTP status.
 */
@Component
public class AiClient {

    private static final Logger log = LoggerFactory.getLogger(AiClient.class);

    static final Duration PER_MODEL = Duration.ofSeconds(12);
    static final Duration TOTAL = Duration.ofSeconds(20);

    private final HttpClient http;
    private final JsonMapper json;
    private final RateLimiter limiter;
    private final String baseUrl;
    private final List<String> models;
    private final String apiKey;
    private final int perMinute;

    // The model that answered last is tried first next time.
    private volatile String preferred;

    @Autowired
    public AiClient(JsonMapper json, RateLimiter limiter,
            @Value("${app.ai.base-url}") String baseUrl,
            @Value("${app.ai.models}") String models,
            @Value("${app.ai.api-key:}") String apiKey,
            @Value("${app.ai.per-minute}") int perMinute) {
        this(HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build(), json, limiter, baseUrl, models,
                apiKey, perMinute);
    }

    AiClient(HttpClient http, JsonMapper json, RateLimiter limiter, String baseUrl, String models, String apiKey,
            int perMinute) {
        this.http = http;
        this.json = json;
        this.limiter = limiter;
        this.baseUrl = baseUrl.replaceAll("/+$", "");
        this.models = Arrays.stream(models.split(",")).map(String::strip).filter(m -> !m.isEmpty()).toList();
        this.apiKey = apiKey == null ? "" : apiKey.strip();
        this.perMinute = perMinute;
    }

    public boolean isEnabled() {
        return !apiKey.isEmpty() && !models.isEmpty();
    }

    /** The model's answer, or empty when AI is off, busy or failing: callers carry on without it. */
    public Optional<String> complete(String system, String user, int maxTokens) {
        if (!isEnabled()) {
            return Optional.empty();
        }
        try {
            // The free API allows about 40 requests a minute for the whole app.
            limiter.consume("ai-provider", "all", perMinute, Duration.ofMinutes(1));
        } catch (RateLimitExceededException e) {
            return Optional.empty();
        }
        long deadline = System.nanoTime() + TOTAL.toNanos();
        // Asked not to think out loud: "/no_think" for Nemotron, chat_template_kwargs for others.
        List<Map<String, String>> messages = List.of(
                Map.of("role", "system", "content", system + "\n/no_think"),
                Map.of("role", "user", "content", user));
        for (String model : order()) {
            long left = deadline - System.nanoTime();
            if (left < Duration.ofSeconds(2).toNanos()) {
                break;
            }
            Duration timeout = Duration.ofNanos(Math.min(left, PER_MODEL.toNanos()));
            try {
                HttpResponse<String> response = send(model, messages, maxTokens, timeout, true);
                // A model that doesn't take those options: ask again plainly.
                if (response.statusCode() == 400 || response.statusCode() == 422) {
                    response = send(model, messages, maxTokens, timeout, false);
                }
                if (response.statusCode() != 200) {
                    log.warn("AI model {} answered {}", model, response.statusCode());
                    continue;
                }
                Optional<String> text = content(response.body());
                if (text.isPresent()) {
                    preferred = model;
                    return text;
                }
                log.warn("AI model {} gave no answer", model);
            } catch (java.io.IOException | JacksonException e) {
                log.warn("AI model {} failed: {}", model, e.getClass().getSimpleName());
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                return Optional.empty();
            }
        }
        return Optional.empty();
    }

    private List<String> order() {
        String first = preferred;
        if (first == null || !models.contains(first)) {
            return models;
        }
        List<String> ordered = new ArrayList<>(List.of(first));
        models.stream().filter(m -> !m.equals(first)).forEach(ordered::add);
        return ordered;
    }

    private HttpResponse<String> send(String model, List<Map<String, String>> messages, int maxTokens,
            Duration timeout, boolean quiet) throws java.io.IOException, InterruptedException {
        Map<String, Object> body = new HashMap<>();
        body.put("model", model);
        body.put("messages", messages);
        // Room for reasoning models that think anyway; their thinking is thrown away.
        body.put("max_tokens", maxTokens + 1500);
        body.put("temperature", 0.1);
        body.put("stream", false);
        if (quiet) {
            body.put("chat_template_kwargs", Map.of("enable_thinking", false, "thinking", false));
        }
        HttpRequest request = HttpRequest.newBuilder(URI.create(baseUrl + "/chat/completions"))
                .timeout(timeout)
                .header("Authorization", "Bearer " + apiKey)
                .header("Content-Type", "application/json")
                .header("Accept", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(json.writeValueAsString(body)))
                .build();
        return http.send(request, HttpResponse.BodyHandlers.ofString());
    }

    // The reply's text without any <think>…</think>; thinking that never finished means no answer.
    Optional<String> content(String body) {
        JsonNode node = json.readTree(body).path("choices").path(0).path("message").path("content");
        String text = node.isMissingNode() || node.isNull() || node.isContainer() ? "" : node.asText();
        text = text.replaceAll("(?s)<think>.*?</think>", "").replaceAll("(?s)<think>.*$", "").strip();
        return text.isEmpty() ? Optional.empty() : Optional.of(text);
    }
}
