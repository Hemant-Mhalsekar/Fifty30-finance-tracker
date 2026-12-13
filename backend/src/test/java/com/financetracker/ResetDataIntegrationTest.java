package com.financetracker;

import static org.hamcrest.Matchers.nullValue;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.RequestBuilder;

import jakarta.servlet.http.Cookie;

class ResetDataIntegrationTest extends AbstractIntegrationTest {

    private static final String PASSWORD = "password123";
    private static final String[] DATA_TABLES = {"expenses", "recurring_expenses", "categories", "cycles"};

    @Test
    void resetNeedsThePasswordAndChangesNothingWithoutIt() throws Exception {
        mockMvc.perform(post("/api/account/reset")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(password(PASSWORD)))
                .andExpect(status().isUnauthorized());

        String token = registerUserAndGetToken();
        onboardUser(token);
        logExpense(token);
        UUID userId = userId(token);

        mockMvc.perform(reset(token, password("wrong-password")))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value("Password is incorrect"));
        mockMvc.perform(reset(token, "{}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value("Password is required"));

        for (String table : DATA_TABLES) {
            if (!table.equals("recurring_expenses")) {
                assertTrue(count(table, userId) > 0, table);
            }
        }
        mockMvc.perform(get("/api/me").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(jsonPath("$.payDay").value(25));
    }

    @Test
    void resetDeletesAllTheDataKeepsTheAccountAndSetupStartsAgain() throws Exception {
        String email = nextUniqueEmail();
        MvcResult registered = mockMvc.perform(post("/api/auth/register")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"email\":\"" + email + "\",\"password\":\"" + PASSWORD + "\",\"name\":\"Asha\"}"))
                .andExpect(status().isCreated())
                .andReturn();
        String token = jsonMapper.readTree(registered.getResponse().getContentAsString()).get("accessToken").asText();
        Cookie refresh = registered.getResponse().getCookie("refresh_token");
        assertNotNull(refresh);
        UUID userId = userId(token);

        mockMvc.perform(post("/api/onboarding")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"salaryPaise\":5000000,\"payDay\":25,\"openingBalancePaise\":100000}"))
                .andExpect(status().isCreated());
        logExpense(token);
        mockMvc.perform(post("/api/recurring-expenses")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"categoryId\":\"" + findCategoryIdByName(token, "Rent")
                                + "\",\"amountPaise\":1500000,\"description\":\"Rent\",\"dayOfMonth\":5}"))
                .andExpect(status().isCreated());
        mockMvc.perform(put("/api/settings/pay-day")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"payDay\":1}"))
                .andExpect(status().isOk());
        mockMvc.perform(put("/api/notifications/settings")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"recurringDue\":false,\"eveningReminder\":true,\"budgetAlerts\":true,"
                                + "\"cycleSummary\":true}"))
                .andExpect(status().isOk());
        jdbcTemplate.update("INSERT INTO notification_log (user_id, kind, period_key) VALUES (?, 'TEST', 'x')", userId);

        // Someone else's data must not be touched.
        String other = registerUserAndGetToken();
        onboardUser(other);
        logExpense(other);
        UUID otherId = userId(other);

        mockMvc.perform(reset(token, password(PASSWORD))).andExpect(status().isNoContent());

        for (String table : DATA_TABLES) {
            assertEquals(0, count(table, userId), table);
        }
        assertEquals(0, count("notification_log", userId));
        for (String table : new String[] {"expenses", "categories", "cycles"}) {
            assertTrue(count(table, otherId) > 0, table);
        }

        // The account, name and notification settings stay; the setup answers are gone.
        mockMvc.perform(get("/api/me").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.email").value(email))
                .andExpect(jsonPath("$.name").value("Asha"))
                .andExpect(jsonPath("$.payDay").value(nullValue()))
                .andExpect(jsonPath("$.pendingPayDay").value(nullValue()))
                .andExpect(jsonPath("$.openingBalancePaise").value(nullValue()));
        mockMvc.perform(get("/api/notifications/settings").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(jsonPath("$.recurringDue").value(false));
        mockMvc.perform(get("/api/cycles/current").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isConflict());

        // Still signed in: the session was not ended.
        mockMvc.perform(post("/api/auth/refresh").cookie(refresh)).andExpect(status().isOk());

        // Setup works again and brings back the default categories.
        onboardUser(token);
        findCategoryIdByName(token, "Rent");
        findCategoryIdByName(token, "Other");
        mockMvc.perform(get("/api/expenses").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(jsonPath("$.totalItems").value(0));
        mockMvc.perform(get("/api/recurring-expenses").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(jsonPath("$").isEmpty());
    }

    // ---- helpers ----

    private RequestBuilder reset(String token, String content) {
        return post("/api/account/reset")
                .header(HttpHeaders.AUTHORIZATION, bearer(token))
                .contentType(MediaType.APPLICATION_JSON)
                .content(content);
    }

    private static String password(String password) {
        return "{\"password\":\"" + password + "\"}";
    }

    private void logExpense(String token) throws Exception {
        mockMvc.perform(post("/api/expenses")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amountPaise\":1000,\"categoryId\":\"" + findCategoryIdByName(token, "Dining")
                                + "\",\"description\":\"Tea\"}"))
                .andExpect(status().isCreated());
    }

    private int count(String table, UUID userId) {
        Integer n = jdbcTemplate.queryForObject(
                "SELECT count(*) FROM " + table + " WHERE user_id = ?", Integer.class, userId);
        return n != null ? n : 0;
    }

    private UUID userId(String token) throws Exception {
        MvcResult me = mockMvc.perform(get("/api/me").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andReturn();
        return UUID.fromString(jsonMapper.readTree(me.getResponse().getContentAsString()).get("id").asText());
    }
}
