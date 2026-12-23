package com.financetracker;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;

import org.hamcrest.Matchers;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.ResultActions;

import com.sun.net.httpserver.HttpServer;

// Ask Fifty30 against a stand-in for the chat API. The stand-in only returns filters; every total
// in the answers comes from the database, and a filter that's off (future dates, a made-up
// category) is corrected or dropped.
class AskIntegrationTest extends AbstractIntegrationTest {

    private static final List<String> SENT = new CopyOnWriteArrayList<>();
    private static final HttpServer AI = start();

    private static HttpServer start() {
        try {
            HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
            server.createContext("/v1/chat/completions", exchange -> {
                String body = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
                SENT.add(body);
                LocalDate today = LocalDate.now(ZoneId.of("Asia/Kolkata"));
                String filter;
                if (body.contains("late at night")) {
                    filter = """
                            {"understood": true, "from": "%s", "to": "%s", "category": null, "type": null,
                             "search": "swiggy", "breakdown": "none"}""".formatted(today.minusDays(10), today);
                } else if (body.contains("all go lately")) {
                    // A category name the person doesn't have, and an end date in the future.
                    filter = """
                            {"understood": true, "from": "%s", "to": "%s", "category": "Made up", "type": null,
                             "search": null, "breakdown": "category"}""".formatted(today.minusDays(10), today.plusDays(30));
                } else if (body.contains("Show my dining")) {
                    filter = """
                            {"understood": true, "from": null, "to": null, "category": "dining", "type": "WANT",
                             "search": "dining", "breakdown": "place"}""";
                } else {
                    filter = "{\"understood\": false}";
                }
                reply(exchange, 200, "{\"choices\":[{\"message\":{\"content\":"
                        + "\"" + filter.replace("\"", "\\\"").replace("\n", " ") + "\"}}]}");
            });
            server.start();
            return server;
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }

    private static void reply(com.sun.net.httpserver.HttpExchange exchange, int status, String body) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().set("Content-Type", "application/json");
        exchange.sendResponseHeaders(status, bytes.length);
        try (OutputStream out = exchange.getResponseBody()) {
            out.write(bytes);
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

    @Test
    void questionsBecomeCheckedSearchesAndTheAnswerUsesFifty30sOwnTotals() throws Exception {
        String token = registerUserAndGetToken();
        mockMvc.perform(post("/api/ask")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(Map.of("question", "how much on swiggy"))))
                .andExpect(status().isConflict());
        onboardUser(token);
        LocalDate today = LocalDate.now(ZoneId.of("Asia/Kolkata"));
        logExpense(token, "Dining", 45_000, "Swiggy dinner", today);
        logExpense(token, "Dining", 30_000, "swiggy", today);
        logExpense(token, "Dining", 50_000, "Cafe", today);
        logExpense(token, "Rent", 1_500_000, "Rent", today);
        logExpense(token, "Investments", 500_000, "SIP", today);

        String range = "from %s to %s".formatted(
                today.minusDays(10).format(java.time.format.DateTimeFormatter.ofPattern(
                        today.minusDays(10).getYear() == today.getYear() ? "d MMM" : "d MMM yyyy",
                        java.util.Locale.ENGLISH)),
                today.format(java.time.format.DateTimeFormatter.ofPattern("d MMM yyyy", java.util.Locale.ENGLISH)));

        ask(token, "How much did I spend on swiggy late at night?")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.answer").value("You spent ₹750 on \"swiggy\" " + range + ", across 2 expenses."))
                .andExpect(jsonPath("$.totalPaise").value(75_000))
                .andExpect(jsonPath("$.filter.search").value("swiggy"))
                .andExpect(jsonPath("$.usedAi").value(true));

        // The made-up category is dropped, the end date is today, investments are left out.
        ask(token, "Where did it all go lately?")
                .andExpect(jsonPath("$.filter.to").value(today.toString()))
                .andExpect(jsonPath("$.filter.categoryId").value(Matchers.nullValue()))
                .andExpect(jsonPath("$.totalPaise").value(1_625_000))
                .andExpect(jsonPath("$.breakdown[0].label").value("Rent"))
                .andExpect(jsonPath("$.breakdown[1].label").value("Dining"))
                .andExpect(jsonPath("$.breakdown.length()").value(2))
                .andExpect(jsonPath("$.answer").value(Matchers.endsWith(
                        "Most went to Rent (₹15,000), Dining (₹1,250).")));

        // A category of the person's (any case): its type and a search for its own name are dropped,
        // a breakdown with a category is dropped, and no dates means this pay cycle.
        ask(token, "Show my dining")
                .andExpect(jsonPath("$.filter.categoryId").value(findCategoryIdByName(token, "Dining").toString()))
                .andExpect(jsonPath("$.filter.type").value(Matchers.nullValue()))
                .andExpect(jsonPath("$.filter.search").value(Matchers.nullValue()))
                .andExpect(jsonPath("$.breakdown.length()").value(0))
                .andExpect(jsonPath("$.totalPaise").value(125_000));

        ask(token, "What's the weather like?")
                .andExpect(jsonPath("$.answer").value(Matchers.nullValue()))
                .andExpect(jsonPath("$.message").value(com.financetracker.ask.AskService.NOT_UNDERSTOOD));

        // The AI is only sent the question and the category names, never an expense or an amount.
        assertTrue(SENT.stream().anyMatch(s -> s.contains("Dining")));
        assertFalse(SENT.stream().anyMatch(s -> s.contains("Swiggy dinner") || s.contains("15000")));

        mockMvc.perform(post("/api/ask")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(Map.of("question", " "))))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value("Question is required"));
    }

    private ResultActions ask(String token, String question) throws Exception {
        return mockMvc.perform(post("/api/ask")
                .header(HttpHeaders.AUTHORIZATION, bearer(token))
                .contentType(MediaType.APPLICATION_JSON)
                .content(jsonMapper.writeValueAsString(Map.of("question", question))));
    }

    private void logExpense(String token, String category, long amountPaise, String description, LocalDate date)
            throws Exception {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("amountPaise", amountPaise);
        body.put("categoryId", findCategoryIdByName(token, category).toString());
        body.put("description", description);
        body.put("expenseDate", date.toString());
        mockMvc.perform(post("/api/expenses")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(body)))
                .andExpect(status().isCreated());
    }
}
