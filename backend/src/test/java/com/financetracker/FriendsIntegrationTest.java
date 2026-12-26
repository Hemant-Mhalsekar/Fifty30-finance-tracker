package com.financetracker;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import tools.jackson.databind.JsonNode;

class FriendsIntegrationTest extends AbstractIntegrationTest {

    @Test
    void splittingKeepsYourShareInTheBudgetAndFriendsOweTheRestUntilTheySettle() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);
        String dining = findCategoryIdByName(token, "Dining").toString();

        String asha = call(token, post("/api/friends"), Map.of("name", "  Asha "), 201).get("id").asText();
        String ravi = call(token, post("/api/friends"), Map.of("name", "Ravi"), 201).get("id").asText();
        call(token, post("/api/friends"), Map.of("name", "asha"), 409);
        call(token, post("/api/friends"), Map.of("name", " "), 400);

        long wantsBefore = wantsSpent(token);
        String expense = call(token, post("/api/expenses"), Map.of("amountPaise", 120_000, "categoryId", dining,
                "description", "Dinner"), 201).get("id").asText();

        // ₹1,200 dinner: Asha and Ravi owe ₹400 each, your share is ₹400.
        JsonNode split = call(token, put("/api/expenses/" + expense + "/split"), Map.of("shares", List.of(
                Map.of("friendId", asha, "amountPaise", 40_000), Map.of("friendId", ravi, "amountPaise", 40_000))), 200);
        assertEquals(40_000, split.get("amountPaise").asLong());
        assertEquals(80_000, split.get("sharedPaise").asLong());
        assertEquals(wantsBefore + 40_000, wantsSpent(token));

        JsonNode shown = call(token, get("/api/expenses/" + expense + "/split"), null, 200);
        assertEquals(120_000, shown.get("totalPaise").asLong());
        assertEquals(40_000, shown.get("yourPaise").asLong());
        assertEquals("Asha", shown.get("shares").get(0).get("name").asText());

        // Changing the split keeps the whole ₹1,200; shares can't take all of it.
        call(token, put("/api/expenses/" + expense + "/split"), Map.of("shares", List.of(
                Map.of("friendId", asha, "amountPaise", 120_000))), 400);
        call(token, put("/api/expenses/" + expense + "/split"), Map.of("shares", List.of(
                Map.of("friendId", asha, "amountPaise", 60_000))), 200);
        assertEquals(wantsBefore + 60_000, wantsSpent(token));

        JsonNode friends = call(token, get("/api/friends"), null, 200);
        assertEquals("Asha", friends.get(0).get("name").asText());
        assertEquals(60_000, friends.get(0).get("owedPaise").asLong());
        assertEquals(0, friends.get(1).get("owedPaise").asLong());

        // Can't remove someone who owes; part, then the rest, settles it.
        call(token, delete("/api/friends/" + asha), null, 409);
        assertEquals(10_000, call(token, post("/api/friends/" + asha + "/settle"), Map.of("amountPaise", 50_000), 200)
                .get("owedPaise").asLong());
        call(token, post("/api/friends/" + asha + "/settle"), Map.of("amountPaise", 20_000), 400);
        assertEquals(0, call(token, post("/api/friends/" + asha + "/settle"), Map.of(), 200).get("owedPaise").asLong());
        call(token, post("/api/friends/" + asha + "/settle"), Map.of(), 409);

        JsonNode history = call(token, get("/api/friends/" + asha + "/history"), null, 200).get("entries");
        assertEquals(3, history.size());

        // Un-splitting gives the whole amount back to you.
        assertEquals(120_000, call(token, put("/api/expenses/" + expense + "/split"), Map.of("shares", List.of()), 200)
                .get("amountPaise").asLong());
        call(token, delete("/api/friends/" + ravi), null, 204);

        // Someone else's friend or expense is not found.
        String other = registerUserAndGetToken();
        onboardUser(other);
        call(other, get("/api/friends/" + asha + "/history"), null, 404);
        call(other, get("/api/expenses/" + expense + "/split"), null, 404);
    }

    private long wantsSpent(String token) throws Exception {
        return call(token, get("/api/cycles/current/report"), null, 200).get("wants").get("spentPaise").asLong();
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
