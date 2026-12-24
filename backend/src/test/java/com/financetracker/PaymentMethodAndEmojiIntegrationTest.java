package com.financetracker;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

import org.hamcrest.Matchers;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;

import tools.jackson.databind.JsonNode;

// An expense can say how it was paid; any category, Other included, can have an emoji.
class PaymentMethodAndEmojiIntegrationTest extends AbstractIntegrationTest {

    @Test
    void anExpenseKeepsItsPaymentMethodAndAnEditCanChangeOrClearIt() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);
        UUID dining = findCategoryIdByName(token, "Dining");
        Map<String, Object> body = new HashMap<>(Map.of("amountPaise", 45_000, "categoryId", dining,
                "description", "Zomato", "paymentMethod", "UPI"));
        String created = mockMvc.perform(post("/api/expenses")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(body)))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.paymentMethod").value("UPI"))
                .andReturn().getResponse().getContentAsString();
        String id = jsonMapper.readTree(created).get("id").asText();

        body.put("paymentMethod", "CARD");
        mockMvc.perform(put("/api/expenses/" + id)
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(body)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.paymentMethod").value("CARD"));

        body.remove("paymentMethod");
        mockMvc.perform(put("/api/expenses/" + id)
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(body)))
                .andExpect(jsonPath("$.paymentMethod").doesNotExist());

        body.put("paymentMethod", "CHEQUE");
        mockMvc.perform(post("/api/expenses")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(body)))
                .andExpect(status().isBadRequest());
    }

    @Test
    void categoriesCanHaveAnEmojiIncludingOther() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);
        String created = mockMvc.perform(post("/api/categories")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\":\"Pets\",\"type\":\"WANT\",\"emoji\":\"🐶\"}"))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.emoji").value("🐶"))
                .andReturn().getResponse().getContentAsString();
        JsonNode pets = jsonMapper.readTree(created);

        UUID other = findCategoryIdByName(token, "Other");
        mockMvc.perform(patch("/api/categories/" + other)
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"emoji\":\"📦\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.emoji").value("📦"));
        // Other still can't be renamed.
        mockMvc.perform(patch("/api/categories/" + other)
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\":\"Misc\"}"))
                .andExpect(status().isConflict());

        // "" removes it; words aren't an emoji.
        mockMvc.perform(patch("/api/categories/" + pets.get("id").asText())
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"emoji\":\"\"}"))
                .andExpect(jsonPath("$.emoji").doesNotExist());
        mockMvc.perform(patch("/api/categories/" + pets.get("id").asText())
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"emoji\":\"dog\"}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value("Choose one emoji"));

        mockMvc.perform(get("/api/categories").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk());
    }

    @Test
    void aCategoryCanHaveALimitPerCycleAndLoseItAgain() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token, 5_000_000L, 1);
        UUID dining = findCategoryIdByName(token, "Dining");
        UUID other = findCategoryIdByName(token, "Other");

        mockMvc.perform(patch("/api/categories/" + dining).header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content("{\"limitPaise\": 300000}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.limitPaise").value(300_000));
        // Other can have one too, like an emoji.
        mockMvc.perform(patch("/api/categories/" + other).header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content("{\"limitPaise\": 100000}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.limitPaise").value(100_000));
        // Less than ₹1 is refused; 0 removes the limit.
        mockMvc.perform(patch("/api/categories/" + dining).header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content("{\"limitPaise\": 50}"))
                .andExpect(status().isBadRequest());
        mockMvc.perform(patch("/api/categories/" + dining).header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content("{\"limitPaise\": 0}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.limitPaise").value(Matchers.nullValue()));
        // A new category can start with one.
        mockMvc.perform(post("/api/categories").header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\": \"Books\", \"type\": \"WANT\", \"limitPaise\": 150000}"))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.limitPaise").value(150_000));
    }
}
