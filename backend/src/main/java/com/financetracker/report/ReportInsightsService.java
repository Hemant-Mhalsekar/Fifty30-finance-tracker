package com.financetracker.report;

import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.ratelimit.RateLimitExceededException;
import com.financetracker.ratelimit.RateLimiter;
import com.financetracker.smartadd.AiClient;

/**
 * The Reports page's highlights and saving tips in friendly words. The page works out every figure
 * itself and sends them as plain sentences (the facts); the AI only rewords them, and an answer with
 * a number that isn't in the facts is thrown away. Without AI, or when it fails, there are no lines
 * and the page keeps its own sentences. Answers are kept for a while per person and facts, so opening
 * the page again doesn't ask the AI again until the numbers change.
 */
@Service
public class ReportInsightsService {

    public record Insights(List<String> lines, boolean usedAi) {
        static final Insights PLAIN = new Insights(List.of(), false);
    }

    static final int MAX_FACTS = 10;
    static final int MAX_FACT_LENGTH = 300;
    static final String FACTS_RANGE = "Send between 1 and %d facts".formatted(MAX_FACTS);
    static final String FACT_TOO_LONG = "Each fact must be at most %d characters".formatted(MAX_FACT_LENGTH);
    private static final int KEPT = 500;

    private final AiClient ai;
    private final RateLimiter limiter;
    private final int dailyLimit;
    // Least recently used first; small, and only a cache: losing it costs one AI call.
    private final Map<String, Insights> kept = new LinkedHashMap<>(64, 0.75f, true) {
        @Override
        protected boolean removeEldestEntry(Map.Entry<String, Insights> eldest) {
            return size() > KEPT;
        }
    };

    public ReportInsightsService(AiClient ai, RateLimiter limiter, @Value("${app.ai.daily-limit}") int dailyLimit) {
        this.ai = ai;
        this.limiter = limiter;
        this.dailyLimit = dailyLimit;
    }

    public Insights insights(UUID userId, List<String> facts) {
        List<String> clean = validate(facts);
        if (!ai.isEnabled()) {
            return Insights.PLAIN;
        }
        String key = userId + ":" + CycleSummaryService.hash(clean);
        synchronized (kept) {
            Insights known = kept.get(key);
            if (known != null) {
                return known;
            }
        }
        if (!allowAi(userId)) {
            return Insights.PLAIN;
        }
        String system = """
                You explain a person's spending report in an Indian budgeting app.
                Write exactly 3 short lines, each under 140 characters, one per line, nothing else.
                Lines 1 and 2: the most useful things the facts say about where the money goes.
                Line 3: one specific, practical way to save, taken from the facts.
                Use only the facts given. Copy every amount and percentage exactly as written; never
                calculate, round or invent a number. Plain, warm and specific. No greetings, no emojis,
                no bullet points.""";
        Optional<List<String>> written = ai.complete(system, String.join("\n", clean), 300)
                .flatMap(answer -> CycleSummaryService.checked(answer, clean));
        if (written.isEmpty()) {
            return Insights.PLAIN;
        }
        Insights result = new Insights(written.get(), true);
        synchronized (kept) {
            kept.put(key, result);
        }
        return result;
    }

    static List<String> validate(List<String> facts) {
        List<String> clean = facts == null ? List.of()
                : facts.stream().filter(f -> f != null && !f.isBlank()).map(String::strip).toList();
        if (clean.isEmpty() || clean.size() > MAX_FACTS) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, FACTS_RANGE);
        }
        if (clean.stream().anyMatch(f -> f.length() > MAX_FACT_LENGTH)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, FACT_TOO_LONG);
        }
        return clean;
    }

    private boolean allowAi(UUID userId) {
        try {
            limiter.consume("ai-user", userId.toString(), dailyLimit, Duration.ofDays(1));
            return true;
        } catch (RateLimitExceededException e) {
            return false;
        }
    }
}
