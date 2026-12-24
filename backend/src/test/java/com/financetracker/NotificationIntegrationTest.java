package com.financetracker;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Primary;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.ResultActions;

import com.financetracker.notification.PushMessage;
import com.financetracker.notification.PushSender;

class NotificationIntegrationTest extends AbstractIntegrationTest {

    // Stands in for FCM: records what would be sent, answers as told.
    @TestConfiguration
    static class CapturingPush {
        @Bean
        @Primary
        CapturingPushSender capturingPushSender() {
            return new CapturingPushSender();
        }
    }

    static class CapturingPushSender implements PushSender {
        record Sent(String deviceToken, PushMessage message) {
        }

        final List<Sent> sent = new CopyOnWriteArrayList<>();
        final Map<String, Delivery> answers = new ConcurrentHashMap<>();

        @Override
        public Delivery send(String deviceToken, PushMessage message) {
            sent.add(new Sent(deviceToken, message));
            return answers.getOrDefault(deviceToken, Delivery.DELIVERED);
        }

        @Override
        public boolean enabled() {
            return true;
        }
    }

    @Autowired
    private CapturingPushSender push;

    @BeforeEach
    void clear() {
        push.sent.clear();
        push.answers.clear();
    }

    @Test
    void registerNeedsAPlausibleFcmToken() throws Exception {
        String token = registerUserAndGetToken();
        mockMvc.perform(get("/api/notifications/status").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.enabled").value(true));
        mockMvc.perform(post("/api/notifications/devices").contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isUnauthorized());

        expect(register(token, "{}"), 400, "Device token is required");
        expect(register(token, body("  ")), 400, "Device token is required");
        for (String bad : new String[] {"short", "has spaces in it, which FCM never uses", "a/b/c-path-like-token-value",
                "x".repeat(4097)}) {
            expect(register(token, body(bad)), 400, "Invalid device token");
        }

        register(token, body(deviceToken())).andExpect(status().isNoContent());
        register(token, body(deviceToken())).andExpect(status().isNoContent());
        assertEquals(2, devices(token));
    }

    @Test
    void aSharedPhoneMovesToWhoeverRegisteredLastAndRemoveOnlyTouchesYourOwn() throws Exception {
        String alice = registerUserAndGetToken();
        String bob = registerUserAndGetToken();
        String phone = deviceToken();

        register(alice, body(phone)).andExpect(status().isNoContent());
        register(bob, body(phone)).andExpect(status().isNoContent());
        assertEquals(0, devices(alice));
        assertEquals(1, devices(bob));

        // Alice cannot switch off Bob's phone; an unknown token is simply already off.
        remove(alice, phone).andExpect(status().isNoContent());
        assertEquals(1, devices(bob));
        remove(bob, phone).andExpect(status().isNoContent());
        assertEquals(0, devices(bob));
        expect(remove(bob, " "), 400, "Device token is required");
    }

    @Test
    void keepsTheTenNewestDevices() throws Exception {
        String token = registerUserAndGetToken();
        for (int i = 0; i < 12; i++) {
            register(token, body(deviceToken())).andExpect(status().isNoContent());
        }
        assertEquals(10, devices(token));
    }

    @Test
    void testPushGoesToEveryDeviceAndForgetsOnesThatAreGone() throws Exception {
        String token = registerUserAndGetToken();
        expect(mockMvc.perform(post("/api/notifications/test").header(HttpHeaders.AUTHORIZATION, bearer(token))), 409,
                "Turn on notifications on a device first");

        String phone = deviceToken();
        String oldPhone = deviceToken();
        register(token, body(phone)).andExpect(status().isNoContent());
        register(token, body(oldPhone)).andExpect(status().isNoContent());
        push.answers.put(oldPhone, PushSender.Delivery.GONE);

        mockMvc.perform(post("/api/notifications/test").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isAccepted())
                .andExpect(jsonPath("$.devices").value(2))
                .andExpect(jsonPath("$.delivered").value(1));
        assertEquals(2, push.sent.size());
        assertEquals("Notifications are on", push.sent.getFirst().message().title());
        assertEquals("/settings", push.sent.getFirst().message().url());
        // FCM said the old phone's token is gone, so it is no longer stored.
        assertEquals(1, devices(token));
    }

    @Test
    void settingsStartAllOnAndSaveAllFour() throws Exception {
        String token = registerUserAndGetToken();
        mockMvc.perform(get("/api/notifications/settings").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.recurringDue").value(true))
                .andExpect(jsonPath("$.eveningReminder").value(true))
                .andExpect(jsonPath("$.budgetAlerts").value(true))
                .andExpect(jsonPath("$.cycleSummary").value(true));

        expect(putSettings(token, "{\"recurringDue\":false}"), 400, "All four settings are required");
        putSettings(token, "{\"recurringDue\":false,\"eveningReminder\":true,\"budgetAlerts\":false,\"cycleSummary\":true}")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.recurringDue").value(false));
        mockMvc.perform(get("/api/notifications/settings").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(jsonPath("$.recurringDue").value(false))
                .andExpect(jsonPath("$.eveningReminder").value(true))
                .andExpect(jsonPath("$.budgetAlerts").value(false))
                .andExpect(jsonPath("$.cycleSummary").value(true))
                // Left out by an app that doesn't know it yet: it stays on.
                .andExpect(jsonPath("$.goalMilestones").value(true));
        putSettings(token, "{\"recurringDue\":false,\"eveningReminder\":true,\"budgetAlerts\":false,"
                + "\"cycleSummary\":true,\"goalMilestones\":false}")
                .andExpect(jsonPath("$.goalMilestones").value(false));
        // Still off when an older app saves the other four.
        putSettings(token, "{\"recurringDue\":true,\"eveningReminder\":true,\"budgetAlerts\":true,\"cycleSummary\":true}")
                .andExpect(jsonPath("$.goalMilestones").value(false));
    }

    // ---- helpers ----

    // Shaped like a real FCM registration token: an id, a colon, then a long base64url-like part.
    private static String deviceToken() {
        return "c" + UUID.randomUUID().toString().replace("-", "") + ":APA91b" + UUID.randomUUID().toString().replace("-", "_");
    }

    private ResultActions register(String token, String content) throws Exception {
        return mockMvc.perform(post("/api/notifications/devices")
                .header(HttpHeaders.AUTHORIZATION, bearer(token))
                .contentType(MediaType.APPLICATION_JSON)
                .content(content));
    }

    private ResultActions remove(String token, String device) throws Exception {
        return mockMvc.perform(post("/api/notifications/devices/remove")
                .header(HttpHeaders.AUTHORIZATION, bearer(token))
                .contentType(MediaType.APPLICATION_JSON)
                .content(body(device)));
    }

    private ResultActions putSettings(String token, String content) throws Exception {
        return mockMvc.perform(put("/api/notifications/settings")
                .header(HttpHeaders.AUTHORIZATION, bearer(token))
                .contentType(MediaType.APPLICATION_JSON)
                .content(content));
    }

    private static void expect(ResultActions result, int status, String message) throws Exception {
        result.andExpect(status().is(status)).andExpect(jsonPath("$.message").value(message));
    }

    private static String body(String deviceToken) {
        return "{\"token\":\"" + deviceToken + "\"}";
    }

    private int devices(String token) throws Exception {
        String subject = jsonMapper.readTree(mockMvc.perform(get("/api/me").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andReturn().getResponse().getContentAsString()).get("id").asText();
        Integer count = jdbcTemplate.queryForObject("SELECT count(*) FROM push_devices WHERE user_id = ?",
                Integer.class, UUID.fromString(subject));
        return count == null ? 0 : count;
    }
}
