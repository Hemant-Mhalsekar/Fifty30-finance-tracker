package com.financetracker;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.web.servlet.MvcResult;

import com.financetracker.demo.DemoReadOnlyInterceptor;

import jakarta.servlet.http.Cookie;
import tools.jackson.databind.JsonNode;

// "Try the demo": signs in to the shared demo account, fills an empty cycle with sample data once,
// and lets nobody change anything there.
@TestPropertySource(properties = "app.demo.email=Demo-Account@Example.com")
class DemoIntegrationTest extends AbstractIntegrationTest {

    private static final String DEMO_EMAIL = "demo-account@example.com";

    @Test
    void demoSignsInFillsTheCycleOnceAndIsReadOnly() throws Exception {
        // The account behind the demo is an ordinary account, set up like any other.
        String ownerToken = registerUserAndGetToken(DEMO_EMAIL, "password123");
        onboardUser(ownerToken);

        MvcResult started = mockMvc.perform(post("/api/auth/demo"))
                .andExpect(status().isOk())
                .andReturn();
        String token = json(started).get("accessToken").asText();
        Cookie refresh = started.getResponse().getCookie("refresh_token");
        assertNotNull(refresh, "The demo gets a refresh cookie like a login");

        mockMvc.perform(get("/api/me").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.demo").value(true));

        // Pay day's sample is always there; later ones only up to today.
        long filled = totalExpenses(token);
        assertTrue(filled >= 1, "The empty cycle gets sample expenses");
        mockMvc.perform(post("/api/auth/demo")).andExpect(status().isOk());
        assertEquals(filled, totalExpenses(token), "A second visit adds nothing");

        // No changes, whatever the token came from: the demo button or the account's password.
        UUID dining = findCategoryIdByName(token, "Dining");
        for (String anyToken : new String[] {token, ownerToken}) {
            mockMvc.perform(post("/api/expenses")
                            .header(HttpHeaders.AUTHORIZATION, bearer(anyToken))
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("{\"amountPaise\":10000,\"categoryId\":\"" + dining
                                    + "\",\"description\":\"Chai\"}"))
                    .andExpect(status().isForbidden())
                    .andExpect(jsonPath("$.message").value(DemoReadOnlyInterceptor.READ_ONLY_MESSAGE));
        }
        mockMvc.perform(delete("/api/categories/" + dining).header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isForbidden());
        mockMvc.perform(post("/api/account/reset")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"password\":\"password123\"}"))
                .andExpect(status().isForbidden());
        assertEquals(filled, totalExpenses(token));

        // Staying signed in and logging out still work.
        mockMvc.perform(post("/api/auth/refresh").cookie(refresh)).andExpect(status().isOk());

        // The Android app gets the same demo, with both tokens in the body.
        MvcResult app = mockMvc.perform(post("/api/auth/app/demo")).andExpect(status().isOk()).andReturn();
        JsonNode appTokens = json(app);
        assertEquals(43, appTokens.get("refreshToken").asText().length());
        mockMvc.perform(get("/api/me").header(HttpHeaders.AUTHORIZATION, bearer(appTokens.get("accessToken").asText())))
                .andExpect(jsonPath("$.demo").value(true));
        assertEquals(filled, totalExpenses(token), "Still filled once");

        // Everyone else is untouched.
        String other = registerUserAndGetToken();
        onboardUser(other);
        mockMvc.perform(get("/api/me").header(HttpHeaders.AUTHORIZATION, bearer(other)))
                .andExpect(jsonPath("$.demo").value(false));
        mockMvc.perform(post("/api/expenses")
                        .header(HttpHeaders.AUTHORIZATION, bearer(other))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amountPaise\":10000,\"categoryId\":\"" + findCategoryIdByName(other, "Dining")
                                + "\",\"description\":\"Chai\"}"))
                .andExpect(status().isCreated());
    }

    private long totalExpenses(String token) throws Exception {
        MvcResult result = mockMvc.perform(get("/api/expenses").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andReturn();
        return json(result).get("totalItems").asLong();
    }

    private JsonNode json(MvcResult result) throws Exception {
        return jsonMapper.readTree(result.getResponse().getContentAsString());
    }
}
