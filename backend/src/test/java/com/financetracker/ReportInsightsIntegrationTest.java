package com.financetracker;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;

import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.ResultActions;

import com.sun.net.httpserver.HttpServer;

class ReportInsightsIntegrationTest extends AbstractIntegrationTest {

    private static final AtomicInteger CALLS = new AtomicInteger();
    private static final HttpServer AI = start();

    private static HttpServer start() {
        try {
            HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
            server.createContext("/v1/chat/completions", exchange -> {
                String body = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
                CALLS.incrementAndGet();
                String answer = body.contains("Dining is 61%")
                        ? "Dining takes 61% of your spending, ₹1,320 so far.\\n"
                                + "You are on pace to spend about ₹2,900, well within plan.\\n"
                                + "Ordering in 4 fewer times would keep about ₹660."
                        // A number that isn't in the facts.
                        : "Shopping is 75% of your spending.\\nYou could save ₹5,000 a month.";
                byte[] bytes = ("{\"choices\":[{\"message\":{\"content\":\"" + answer + "\"}}]}")
                        .getBytes(StandardCharsets.UTF_8);
                exchange.getResponseHeaders().set("Content-Type", "application/json");
                exchange.sendResponseHeaders(200, bytes.length);
                try (OutputStream out = exchange.getResponseBody()) {
                    out.write(bytes);
                }
            });
            server.start();
            return server;
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }

    @DynamicPropertySource
    static void ai(DynamicPropertyRegistry registry) {
        registry.add("app.ai.base-url", () -> "http://127.0.0.1:" + AI.getAddress().getPort() + "/v1");
        registry.add("app.ai.models", () -> "good/model");
        registry.add("app.ai.api-key", () -> "test-key");
    }

    @AfterAll
    static void stop() {
        AI.stop(0);
    }

    private ResultActions insights(String token, List<String> facts) throws Exception {
        return mockMvc.perform(post("/api/reports/insights")
                .header(HttpHeaders.AUTHORIZATION, bearer(token))
                .contentType(MediaType.APPLICATION_JSON)
                .content(jsonMapper.writeValueAsString(Map.of("facts", facts))));
    }

    @Test
    void theAiOnlyRewordsFifty30sFiguresAndIsAskedOncePerSetOfFacts() throws Exception {
        String token = registerUserAndGetToken();
        List<String> facts = List.of(
                "Dining is 61% of your spending: ₹1,320 across 8 expenses.",
                "At this pace you'll spend about ₹2,900 this cycle, within your ₹20,000 plan.",
                "Dining: 8 times this cycle. 4 fewer would keep about ₹660.");
        int before = CALLS.get();
        insights(token, facts)
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.usedAi").value(true))
                .andExpect(jsonPath("$.lines.length()").value(3))
                .andExpect(jsonPath("$.lines[2]").value("Ordering in 4 fewer times would keep about ₹660."));
        // The same facts again: the kept answer, no second AI call.
        insights(token, facts).andExpect(jsonPath("$.usedAi").value(true));
        org.junit.jupiter.api.Assertions.assertEquals(before + 1, CALLS.get());
    }

    @Test
    void anAnswerWithAnInventedNumberIsThrownAway() throws Exception {
        String token = registerUserAndGetToken();
        insights(token, List.of("Shopping is 40% of your spending: ₹3,200 across 2 expenses."))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.usedAi").value(false))
                .andExpect(jsonPath("$.lines.length()").value(0));
    }

    @Test
    void factsAreCheckedBeforeAnythingIsSent() throws Exception {
        String token = registerUserAndGetToken();
        insights(token, List.of()).andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value("Send between 1 and 10 facts"));
        insights(token, Collections.nCopies(11, "A fact.")).andExpect(status().isBadRequest());
        insights(token, List.of("x".repeat(301))).andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value("Each fact must be at most 300 characters"));
    }
}
