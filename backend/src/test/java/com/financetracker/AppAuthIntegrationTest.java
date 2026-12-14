package com.financetracker;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.ResultActions;

import tools.jackson.databind.JsonNode;

// The Android app's sign-in: the same rules as the website's, with the refresh token in the body.
class AppAuthIntegrationTest extends AbstractIntegrationTest {

    private static final String PASSWORD = "password123";

    @Test
    void registerAndLoginReturnBothTokensInTheBodyAndSetNoCookie() throws Exception {
        String email = nextUniqueEmail();
        MvcResult registered = mockMvc.perform(post("/api/auth/app/register")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"email\":\"" + email + "\",\"password\":\"" + PASSWORD + "\",\"name\":\"Asha\"}"))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.accountRestored").value(false))
                .andReturn();
        assertNull(registered.getResponse().getHeader(HttpHeaders.SET_COOKIE));
        JsonNode tokens = json(registered);
        mockMvc.perform(get("/api/me").header(HttpHeaders.AUTHORIZATION, bearer(tokens.get("accessToken").asText())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.name").value("Asha"));

        // Same rules as the website: duplicate email, wrong password.
        mockMvc.perform(post("/api/auth/app/register")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"email\":\"" + email + "\",\"password\":\"" + PASSWORD + "\",\"name\":\"Asha\"}"))
                .andExpect(status().isConflict());
        login(email, "wrong-password")
                .andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.message").value("Invalid email or password"));

        MvcResult loggedIn = login(email, PASSWORD).andExpect(status().isOk()).andReturn();
        assertNull(loggedIn.getResponse().getHeader(HttpHeaders.SET_COOKIE));
        assertEquals(43, json(loggedIn).get("refreshToken").asText().length());
    }

    @Test
    void refreshRotatesAllowsOneRetryAndTreatsAnyOtherReuseAsTheft() throws Exception {
        String email = nextUniqueEmail();
        registerUserAndGetToken(email, PASSWORD);
        String first = json(login(email, PASSWORD).andReturn()).get("refreshToken").asText();

        JsonNode second = json(refresh(first).andExpect(status().isOk()).andReturn());
        String secondToken = second.get("refreshToken").asText();
        assertNotEquals(first, secondToken);
        mockMvc.perform(get("/api/me").header(HttpHeaders.AUTHORIZATION, bearer(second.get("accessToken").asText())))
                .andExpect(status().isOk());

        // A lost response: the app sends the old token once more within the grace period.
        refresh(first).andExpect(status().isOk());
        // A third use is reuse: every session of this user ends, including the newest token.
        refresh(first).andExpect(status().isUnauthorized())
                .andExpect(jsonPath("$.message").value("Invalid refresh token"));
        refresh(secondToken).andExpect(status().isUnauthorized());
    }

    @Test
    void logoutRevokesTheTokenAndBadInputIsRefused() throws Exception {
        String email = nextUniqueEmail();
        registerUserAndGetToken(email, PASSWORD);
        String token = json(login(email, PASSWORD).andReturn()).get("refreshToken").asText();

        send("/api/auth/app/logout", "{\"refreshToken\":\"" + token + "\"}").andExpect(status().isNoContent());
        refresh(token).andExpect(status().isUnauthorized());
        // Logging out with an unknown token is not an error.
        send("/api/auth/app/logout", "{\"refreshToken\":\"not-a-real-token\"}").andExpect(status().isNoContent());

        send("/api/auth/app/refresh", "{}")
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value("Refresh token is required"));
        send("/api/auth/app/refresh", "{\"refreshToken\":\"" + "a".repeat(201) + "\"}")
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value("Invalid refresh token"));
        refresh("unknown-token").andExpect(status().isUnauthorized());
    }

    // ---- helpers ----

    private ResultActions login(String email, String password) throws Exception {
        return send("/api/auth/app/login", "{\"email\":\"" + email + "\",\"password\":\"" + password + "\"}");
    }

    private ResultActions refresh(String refreshToken) throws Exception {
        return send("/api/auth/app/refresh", "{\"refreshToken\":\"" + refreshToken + "\"}");
    }

    private ResultActions send(String path, String content) throws Exception {
        return mockMvc.perform(post(path).contentType(MediaType.APPLICATION_JSON).content(content));
    }

    private JsonNode json(MvcResult result) throws Exception {
        return jsonMapper.readTree(result.getResponse().getContentAsString());
    }
}
