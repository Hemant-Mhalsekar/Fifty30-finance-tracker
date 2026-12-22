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
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;

import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;

import com.sun.net.httpserver.HttpServer;

// Smart add's AI fallback against a stand-in for the chat API: a busy model is skipped, its
// thinking is dropped, long numbers never leave the server, and only categories that exist are used.
class SmartAddAiIntegrationTest extends AbstractIntegrationTest {

    private static final List<String> SENT = new CopyOnWriteArrayList<>();
    private static final HttpServer AI = start();

    private static HttpServer start() {
        try {
            HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
            server.createContext("/v1/chat/completions", exchange -> {
                String body = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
                SENT.add(exchange.getRequestHeaders().getFirst("Authorization") + " " + body);
                String today = LocalDate.now(ZoneId.of("Asia/Kolkata")).toString();
                if (body.contains("\"busy/model\"")) {
                    reply(exchange, 429, "{}");
                    return;
                }
                reply(exchange, 200, """
                        {"choices":[{"message":{"content":"<think>hmm</think>Here you go: {\\"expenses\\":[\
                        {\\"amount\\":450,\\"description\\":\\"Coffee with Rahul\\",\\"date\\":\\"%s\\",\\"category\\":\\"Dining\\"},\
                        {\\"amount\\":120,\\"description\\":\\"Stamps\\",\\"date\\":\\"%s\\",\\"category\\":\\"Made up\\"}]}"}}]}\
                        """.formatted(today, today));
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
        registry.add("app.ai.models", () -> "busy/model,good/model");
        registry.add("app.ai.api-key", () -> "test-key");
    }

    @AfterAll
    static void stop() {
        AI.stop(0);
    }

    @Test
    void textWithoutAnAmountGoesToTheAiMaskedAndOnlyRealCategoriesAreKept() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);

        mockMvc.perform(post("/api/smart-add/read")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(Map.of("text",
                                "coffee with rahul four fifty and stamps one twenty, card 4111111111111111"))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.drafts.length()").value(2))
                .andExpect(jsonPath("$.drafts[0].amountPaise").value(45000))
                .andExpect(jsonPath("$.drafts[0].categoryId").value(findCategoryIdByName(token, "Dining").toString()))
                .andExpect(jsonPath("$.drafts[0].usedAi").value(true))
                // "Made up" is not a category: left for the user to pick.
                .andExpect(jsonPath("$.drafts[1].categoryId").value(org.hamcrest.Matchers.nullValue()));

        assertTrue(SENT.stream().anyMatch(s -> s.contains("busy/model")), "The first model was tried");
        assertTrue(SENT.stream().anyMatch(s -> s.contains("good/model")), "Then the next one");
        assertTrue(SENT.stream().allMatch(s -> s.startsWith("Bearer test-key ")));
        assertFalse(SENT.stream().anyMatch(s -> s.contains("4111111111111111")), "Card numbers never leave");
        assertTrue(SENT.stream().anyMatch(s -> s.contains("XXXX")));
    }

    @Test
    void aSpokenLineGetsAShortNameFromTheAi() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);

        // Read without AI as "You know I coffee with rahul": the amount stays, the name comes from the AI.
        mockMvc.perform(post("/api/smart-add/read")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(Map.of("text",
                                "well you know I had coffee with rahul and it came to 450"))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.drafts.length()").value(1))
                .andExpect(jsonPath("$.drafts[0].amountPaise").value(45000))
                .andExpect(jsonPath("$.drafts[0].description").value("Coffee with Rahul"))
                .andExpect(jsonPath("$.drafts[0].categoryId").value(findCategoryIdByName(token, "Dining").toString()))
                .andExpect(jsonPath("$.drafts[0].usedAi").value(true));
    }
}
