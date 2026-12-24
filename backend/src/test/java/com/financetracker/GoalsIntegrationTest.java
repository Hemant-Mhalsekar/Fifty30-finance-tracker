package com.financetracker;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Clock;
import java.time.LocalDate;
import java.util.LinkedHashMap;
import java.util.Map;

import org.hamcrest.Matchers;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MvcResult;

import com.financetracker.goal.GoalService;

// Saving goals: the plan per pay cycle, putting money aside, the checks, and the coach without AI.
class GoalsIntegrationTest extends AbstractIntegrationTest {

    @Autowired
    private Clock clock;

    @Test
    void goalsAreCreatedPlannedFilledAndCoached() throws Exception {
        String token = registerUserAndGetToken();
        mockMvc.perform(get("/api/goals").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isConflict());
        // ₹10,000 a cycle: the savings plan is ₹2,000.
        onboardUser(token, 1_000_000L, 1);
        LocalDate date = LocalDate.now(clock).plusMonths(5);

        MvcResult created = mockMvc.perform(post("/api/goals")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body("  Goa   trip ", 4_000_000L, 800_000L, date)))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.name").value("Goa trip"))
                .andExpect(jsonPath("$.remainingPaise").value(3_200_000))
                .andExpect(jsonPath("$.percent").value(20))
                .andExpect(jsonPath("$.status").value("ACTIVE"))
                .andReturn();
        String id = jsonMapper.readTree(created.getResponse().getContentAsString()).get("id").asText();

        // Put aside: what's left shrinks, the plan follows.
        mockMvc.perform(post("/api/goals/" + id + "/add")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amountPaise\": 200000}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.savedPaise").value(1_000_000))
                .andExpect(jsonPath("$.remainingPaise").value(3_000_000));

        mockMvc.perform(get("/api/goals").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.goals.length()").value(1))
                .andExpect(jsonPath("$.plannedSavingsPaise").value(200_000))
                .andExpect(jsonPath("$.averageSavedPaise").value(Matchers.nullValue()))
                // ₹30,000 left over 6 pay cycles (pay day 1: this month and the next 5).
                .andExpect(jsonPath("$.goals[0].cyclesLeft").value(6))
                .andExpect(jsonPath("$.perCyclePaise").value(500_000))
                .andExpect(jsonPath("$.incomePaise").value(1_000_000))
                .andExpect(jsonPath("$.goals[0].fit").value("OUT_OF_REACH"))
                .andExpect(jsonPath("$.goals[0].incomePercent").value(50))
                // ₹30,000 at ₹2,000 a cycle.
                .andExpect(jsonPath("$.goals[0].realisticCycles").value(15));

        mockMvc.perform(get("/api/goals/coach").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.usedAi").value(false))
                // ₹5,000 a cycle on a ₹10,000 income with a ₹2,000 savings plan: said plainly, with a date that works.
                .andExpect(jsonPath("$.lines[0]").value(Matchers.containsString("50% of your ₹10,000 income: that isn't realistic.")))
                .andExpect(jsonPath("$.lines[1]").value(Matchers.startsWith("Extend the deadline to ")));

        // The form's live check: nothing is saved, and the goal being changed isn't counted twice.
        mockMvc.perform(post("/api/goals/preview")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"id\": \"" + id + "\", \"targetPaise\": 4000000, \"savedPaise\": 1000000,"
                                + " \"targetDate\": \"" + date + "\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.name").value("This goal"))
                .andExpect(jsonPath("$.perCyclePaise").value(500_000))
                .andExpect(jsonPath("$.fit").value("OUT_OF_REACH"));
        mockMvc.perform(get("/api/goals").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(jsonPath("$.goals.length()").value(1));

        // No date, but a plan: ₹10,000 at ₹2,000 a cycle sets the date 5 cycles out.
        mockMvc.perform(post("/api/goals")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\": \"Bike service\", \"targetPaise\": 1000000, \"plannedPaise\": 200000,"
                                + " \"priority\": \"high\", \"horizon\": \"SHORT\"}"))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.priority").value("HIGH"))
                .andExpect(jsonPath("$.horizon").value("SHORT"))
                .andExpect(jsonPath("$.horizonChosen").value(true))
                .andExpect(jsonPath("$.plannedPaise").value(200_000))
                .andExpect(jsonPath("$.targetDate").value(Matchers.notNullValue()))
                // The high-priority goal gets the savings plan first.
                .andExpect(jsonPath("$.fit").value("FITS"));

        // The checks.
        for (var bad : Map.of(
                body(" ", 100L, 0L, date), GoalService.NAME_REQUIRED,
                body("Car", 0L, 0L, date), GoalService.TARGET_RANGE,
                body("Car", 100L, -1L, date), GoalService.SAVED_RANGE,
                body("Car", 100L, 0L, LocalDate.now(clock)), GoalService.DATE_FUTURE,
                body("Car", 100L, 0L, LocalDate.now(clock).plusYears(31)), GoalService.DATE_TOO_FAR,
                "{\"name\": \"Car\", \"targetPaise\": 100}", GoalService.DATE_REQUIRED,
                "{\"name\": \"Car\", \"targetPaise\": 100, \"plannedPaise\": 10, \"priority\": \"URGENT\"}",
                GoalService.PRIORITY_VALUES).entrySet()) {
            mockMvc.perform(post("/api/goals")
                            .header(HttpHeaders.AUTHORIZATION, bearer(token))
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(bad.getKey()))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.message").value(bad.getValue()));
        }

        // Someone else sees none of it and can't touch it.
        String other = registerUserAndGetToken();
        onboardUser(other);
        mockMvc.perform(get("/api/goals").header(HttpHeaders.AUTHORIZATION, bearer(other)))
                .andExpect(jsonPath("$.goals.length()").value(0));
        mockMvc.perform(get("/api/goals/coach").header(HttpHeaders.AUTHORIZATION, bearer(other)))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.message").value(GoalService.NO_GOALS));
        mockMvc.perform(put("/api/goals/" + id)
                        .header(HttpHeaders.AUTHORIZATION, bearer(other))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body("Mine now", 100L, 0L, date)))
                .andExpect(status().isNotFound());

        mockMvc.perform(put("/api/goals/" + id)
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body("Goa trip", 1_000_000L, 1_000_000L, date)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("DONE"))
                .andExpect(jsonPath("$.perCyclePaise").value(0));
        mockMvc.perform(delete("/api/goals/" + id).header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isNoContent());
        mockMvc.perform(delete("/api/goals/" + id).header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isNotFound());
    }

    @Test
    void historyKeepsWhatWentInAndWhen() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token, 1_000_000L, 1);
        MvcResult created = mockMvc.perform(post("/api/goals")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body("Bike", 1_000_000L, 200_000L, LocalDate.now(clock).plusMonths(5))))
                .andExpect(status().isCreated())
                .andReturn();
        String id = jsonMapper.readTree(created.getResponse().getContentAsString()).get("id").asText();
        mockMvc.perform(post("/api/goals/" + id + "/add")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amountPaise\": 300000}"))
                .andExpect(status().isOk());
        // Changed by hand in the form: from ₹5,000 down to ₹4,500.
        mockMvc.perform(put("/api/goals/" + id)
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body("Bike", 1_000_000L, 450_000L, LocalDate.now(clock).plusMonths(5))))
                .andExpect(status().isOk());
        // Past the target: only what fits under the limit counts, and here that's all of it.
        mockMvc.perform(post("/api/goals/" + id + "/add")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amountPaise\": 550000}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.percent").value(100));

        mockMvc.perform(get("/api/goals/" + id + "/history").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(4))
                .andExpect(jsonPath("$[*].kind").value(Matchers.contains("ADD", "EDIT", "ADD", "START")))
                .andExpect(jsonPath("$[*].amountPaise").value(Matchers.contains(550_000, -50_000, 300_000, 200_000)));

        // Someone else's goal is not found, and an edit that leaves the amount alone adds nothing.
        String other = registerUserAndGetToken();
        onboardUser(other, 1_000_000L, 1);
        mockMvc.perform(get("/api/goals/" + id + "/history").header(HttpHeaders.AUTHORIZATION, bearer(other)))
                .andExpect(status().isNotFound());
        mockMvc.perform(put("/api/goals/" + id)
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body("Bike trip", 1_000_000L, 1_000_000L, LocalDate.now(clock).plusMonths(5))))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/goals/" + id + "/history").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(jsonPath("$.length()").value(4));
    }

    @Test
    void dropRestoreBoughtAndWithdraw() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token, 1_000_000L, 1);
        String id = create(token, "Bike", 1_000_000L, 400_000L, LocalDate.now(clock).plusMonths(5));

        // Withdraw: never more than it has; recorded as a negative WITHDRAW.
        send(token, "/api/goals/" + id + "/withdraw", "{\"amountPaise\": 500000}").andExpect(status().isBadRequest());
        send(token, "/api/goals/" + id + "/withdraw", "{\"amountPaise\": 100000}")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.savedPaise").value(300_000));
        mockMvc.perform(get("/api/goals/" + id + "/history").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(jsonPath("$[0].kind").value("WITHDRAW"))
                .andExpect(jsonPath("$[0].amountPaise").value(-100_000));

        // Drop: out of the plan, money and history kept, nothing more goes in until restored.
        send(token, "/api/goals/" + id + "/drop", "{}")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("DROPPED"))
                .andExpect(jsonPath("$.perCyclePaise").value(0))
                .andExpect(jsonPath("$.savedPaise").value(300_000))
                .andExpect(jsonPath("$.droppedAt").exists());
        mockMvc.perform(get("/api/goals").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(jsonPath("$.perCyclePaise").value(0));
        send(token, "/api/goals/" + id + "/add", "{\"amountPaise\": 1000}").andExpect(status().isConflict());
        send(token, "/api/goals/" + id + "/restore", "{}")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("ACTIVE"))
                .andExpect(jsonPath("$.droppedAt").doesNotExist());

        // Bought it: done with a date, even with less saved than the target.
        send(token, "/api/goals/" + id + "/bought", "{}")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("DONE"))
                .andExpect(jsonPath("$.completedAt").exists())
                .andExpect(jsonPath("$.perCyclePaise").value(0));
    }

    @Test
    void putAsideAllSplitsByPriorityThenDateUpToEachGoalsNeed() throws Exception {
        String token = registerUserAndGetToken();
        // ₹1,00,000 a cycle: room for every plan below.
        onboardUser(token, 10_000_000L, 1);
        LocalDate soon = LocalDate.now(clock).plusMonths(2);
        String trip = create(token, "Trip", 600_000L, 0L, soon);
        String phone = create(token, "Phone", 6_000_000L, 0L, soon.plusMonths(10));
        mockMvc.perform(put("/api/goals/" + phone).header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(Map.of("name", "Phone", "targetPaise", 6_000_000,
                                "savedPaise", 0, "targetDate", soon.plusMonths(10).toString(), "priority", "HIGH"))))
                .andExpect(status().isOk());
        long phoneNeeds = jsonMapper.readTree(mockMvc.perform(get("/api/goals")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))).andReturn().getResponse().getContentAsString())
                .get("goals").findValues("perCyclePaise").stream()
                .mapToLong(n -> n.asLong()).max().orElseThrow();

        // High priority first, even with the later date; the rest goes to Trip.
        send(token, "/api/goals/put-aside-all", "{\"amountPaise\": " + (phoneNeeds + 1000) + "}")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.added[0].name").value("Phone"))
                .andExpect(jsonPath("$.added[0].amountPaise").value(phoneNeeds))
                .andExpect(jsonPath("$.added[1].name").value("Trip"))
                .andExpect(jsonPath("$.added[1].amountPaise").value(1000));
        mockMvc.perform(get("/api/goals/" + trip + "/history").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(jsonPath("$[0].kind").value("ADD"));
        send(token, "/api/goals/put-aside-all", "{\"amountPaise\": 0}").andExpect(status().isBadRequest());
    }

    private String create(String token, String name, long target, long saved, LocalDate date) throws Exception {
        MvcResult created = mockMvc.perform(post("/api/goals")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body(name, target, saved, date)))
                .andExpect(status().isCreated())
                .andReturn();
        return jsonMapper.readTree(created.getResponse().getContentAsString()).get("id").asText();
    }

    private org.springframework.test.web.servlet.ResultActions send(String token, String path, String json)
            throws Exception {
        return mockMvc.perform(
                org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post(path)
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json));
    }

    private String body(String name, Long target, Long saved, LocalDate date) throws Exception {
        Map<String, Object> b = new LinkedHashMap<>();
        b.put("name", name);
        b.put("targetPaise", target);
        b.put("savedPaise", saved);
        b.put("targetDate", date.toString());
        return jsonMapper.writeValueAsString(b);
    }
}
