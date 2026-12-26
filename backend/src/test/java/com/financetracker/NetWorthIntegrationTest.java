package com.financetracker;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import tools.jackson.databind.JsonNode;

class NetWorthIntegrationTest extends AbstractIntegrationTest {

    @Test
    void accountsAddUpAndExpensesPaidFromThemMoveTheirBalances() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);
        String dining = findCategoryIdByName(token, "Dining").toString();

        JsonNode empty = call(token, get("/api/net-worth"), null, 200);
        assertEquals(0, empty.get("netWorthPaise").asLong());
        assertEquals(0, empty.get("history").size());

        String bank = call(token, post("/api/accounts"),
                Map.of("name", "HDFC savings", "kind", "BANK", "balancePaise", 5_000_000), 201).get("id").asText();
        String card = call(token, post("/api/accounts"),
                Map.of("name", "Credit card", "kind", "CREDIT_CARD", "balancePaise", 1_000_000), 201).get("id").asText();
        call(token, post("/api/accounts"), Map.of("name", "hdfc SAVINGS", "kind", "BANK", "balancePaise", 1), 409);
        call(token, post("/api/accounts"), Map.of("name", "Gold", "balancePaise", 1), 400);

        // ₹500 from the bank, ₹1,000 on the card.
        String fromBank = expense(token, dining, 50_000, "Lunch", bank).get("id").asText();
        JsonNode onCard = expense(token, dining, 100_000, "Dinner", card);
        assertEquals(card, onCard.get("accountId").asText());

        JsonNode now = call(token, get("/api/net-worth"), null, 200);
        assertEquals(4_950_000, account(now, bank).get("balancePaise").asLong());
        assertEquals(50_000, account(now, bank).get("spentSincePaise").asLong());
        assertEquals(1_100_000, account(now, card).get("balancePaise").asLong());
        assertTrue(account(now, card).get("liability").asBoolean());
        assertEquals(4_950_000, now.get("assetsPaise").asLong());
        assertEquals(1_100_000, now.get("liabilitiesPaise").asLong());
        assertEquals(3_850_000, now.get("netWorthPaise").asLong());
        JsonNode history = now.get("history");
        assertEquals(3_850_000, history.get(history.size() - 1).get("netWorthPaise").asLong());

        // Typing today's balance from the bank app starts again from there.
        call(token, put("/api/accounts/" + bank),
                Map.of("name", "HDFC", "kind", "BANK", "balancePaise", 4_900_000), 200);
        JsonNode typed = call(token, get("/api/net-worth"), null, 200);
        assertEquals(4_900_000, account(typed, bank).get("balancePaise").asLong());
        assertEquals(0, account(typed, bank).get("spentSincePaise").asLong());
        assertEquals("HDFC", account(typed, bank).get("name").asText());

        // Someone else's account can't be used; removing one keeps its expenses.
        String other = registerUserAndGetToken();
        onboardUser(other);
        Map<String, Object> theirs = new HashMap<>(Map.of("amountPaise", 100, "categoryId",
                findCategoryIdByName(other, "Dining").toString(), "description", "Tea", "accountId", bank));
        call(other, post("/api/expenses"), theirs, 404);
        call(token, delete("/api/accounts/" + bank), null, 204);
        JsonNode list = call(token, get("/api/expenses"), null, 200).get("items");
        boolean kept = false;
        for (JsonNode item : list) {
            if (item.get("id").asText().equals(fromBank)) {
                kept = true;
                assertTrue(item.get("accountId").isNull());
            }
        }
        assertTrue(kept);
        assertFalse(call(token, get("/api/net-worth"), null, 200).get("accounts").isEmpty());
    }

    private JsonNode expense(String token, String category, long amount, String description, String account)
            throws Exception {
        return call(token, post("/api/expenses"), Map.of("amountPaise", amount, "categoryId", category,
                "description", description, "accountId", account), 201);
    }

    private static JsonNode account(JsonNode netWorth, String id) {
        for (JsonNode a : netWorth.get("accounts")) {
            if (a.get("id").asText().equals(id)) {
                return a;
            }
        }
        throw new AssertionError("No account " + id + " in " + List.of(netWorth.get("accounts").toString()));
    }

    private JsonNode call(String token, MockHttpServletRequestBuilder request, Object body, int expected)
            throws Exception {
        request.header(HttpHeaders.AUTHORIZATION, bearer(token));
        if (body != null) {
            request.contentType(MediaType.APPLICATION_JSON).content(jsonMapper.writeValueAsString(body));
        }
        String response = mockMvc.perform(request).andExpect(status().is(expected)).andReturn().getResponse()
                .getContentAsString();
        return response.isBlank() ? null : jsonMapper.readTree(response);
    }
}
