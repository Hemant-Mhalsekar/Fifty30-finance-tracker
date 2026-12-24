package com.financetracker;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Clock;
import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.time.temporal.TemporalAdjusters;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CopyOnWriteArrayList;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Primary;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;

import com.financetracker.cycle.BudgetSplit;
import com.financetracker.goal.GoalService;
import com.financetracker.notification.PushMessage;
import com.financetracker.notification.PushSender;
import com.financetracker.notification.Reminders;
import com.financetracker.notification.Rupees;

// Reminders at chosen moments (the real timer is off in tests), against a capturing push sender.
class ReminderIntegrationTest extends AbstractIntegrationTest {

    private static final ZoneId INDIA = ZoneId.of("Asia/Kolkata");

    @TestConfiguration
    static class CapturingPush {
        @Bean
        @Primary
        CapturingPushSender reminderPushSender() {
            return new CapturingPushSender();
        }
    }

    static class CapturingPushSender implements PushSender {
        record Sent(String endpoint, PushMessage message) {
        }

        final List<Sent> sent = new CopyOnWriteArrayList<>();

        @Override
        public Delivery send(String deviceToken, PushMessage message) {
            sent.add(new Sent(deviceToken, message));
            return Delivery.DELIVERED;
        }

        @Override
        public boolean enabled() {
            return true;
        }
    }

    @Autowired
    private CapturingPushSender push;

    @Autowired
    private Reminders reminders;

    @Autowired
    private Clock clock;

    @Autowired
    private GoalService goals;

    @BeforeEach
    void clear() {
        push.sent.clear();
    }

    @Test
    void recurringPaymentDueTodayIsSentOnceFromNineOClock() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);
        String phone = subscribe(token);
        LocalDate today = LocalDate.now(clock);
        UUID rent = findCategoryIdByName(token, "Rent");
        mockMvc.perform(post("/api/recurring-expenses").header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"categoryId\":\"" + rent + "\",\"amountPaise\":1500000,\"description\":\"House rent\","
                                + "\"dayOfMonth\":" + today.getDayOfMonth() + "}"))
                .andExpect(status().isCreated());

        reminders.runDue(at(today, 8, 50));
        assertEquals(List.of(), to(phone));

        reminders.runDue(at(today, 9, 5));
        List<PushMessage> sent = to(phone);
        assertEquals(1, sent.size());
        assertEquals("House rent is due today", sent.getFirst().title());
        assertTrue(sent.getFirst().body().startsWith("₹15,000."), sent.getFirst().body());
        assertEquals("/recurring", sent.getFirst().url());

        // Later runs the same day (or after a restart) send nothing more.
        reminders.runDue(at(today, 9, 15));
        reminders.runDue(at(today, 13, 0));
        assertEquals(1, to(phone).size());
    }

    @Test
    void eveningReminderOnlyWhenNothingWasLoggedToday() throws Exception {
        LocalDate today = LocalDate.now(clock);
        String quiet = registerUserAndGetToken();
        onboardUser(quiet);
        String quietPhone = subscribe(quiet);
        String busy = registerUserAndGetToken();
        onboardUser(busy);
        String busyPhone = subscribe(busy);
        UUID dining = findCategoryIdByName(busy, "Dining");
        mockMvc.perform(post("/api/expenses").header(HttpHeaders.AUTHORIZATION, bearer(busy))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amountPaise\":2000,\"categoryId\":\"" + dining + "\",\"description\":\"Chai\"}"))
                .andExpect(status().isCreated());

        // On a Sunday the weekly summary goes out too, so only the evening reminders are counted.
        reminders.runDue(at(today, 20, 55));
        assertEquals(0, evening(quietPhone));

        reminders.runDue(at(today, 21, 5));
        assertEquals(1, evening(quietPhone));
        assertEquals(0, evening(busyPhone));

        // Switched off: nothing, even on a day with nothing logged.
        String off = registerUserAndGetToken();
        onboardUser(off);
        String offPhone = subscribe(off);
        mockMvc.perform(put("/api/notifications/settings").header(HttpHeaders.AUTHORIZATION, bearer(off))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"recurringDue\":true,\"eveningReminder\":false,\"budgetAlerts\":true,"
                                + "\"cycleSummary\":true}"))
                .andExpect(status().isOk());
        reminders.runDue(at(today, 21, 15));
        assertEquals(0, evening(offPhone));
        assertEquals(1, evening(quietPhone));
        // Too late at night for anyone.
        assertEquals(0, reminders.runDue(at(today, 23, 45)));
    }

    @Test
    void sundaySummaryOfTheWeekThatIsEnding() throws Exception {
        LocalDate sunday = LocalDate.now(clock).with(TemporalAdjusters.previousOrSame(DayOfWeek.SUNDAY));
        String token = registerUserAndGetToken();
        onboardUser(token);
        String phone = subscribe(token);
        UUID groceries = findCategoryIdByName(token, "Groceries");
        mockMvc.perform(post("/api/expenses").header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amountPaise\":425000,\"categoryId\":\"" + groceries
                                + "\",\"description\":\"Big shop\",\"expenseDate\":\"" + sunday + "\"}"))
                .andExpect(status().isCreated());

        reminders.runDue(at(sunday, 18, 30));
        assertEquals(List.of(), titles(phone));
        reminders.runDue(at(sunday, 19, 30));
        List<PushMessage> sent = to(phone);
        assertEquals(1, sent.size());
        assertEquals("Your week", sent.getFirst().title());
        assertTrue(sent.getFirst().body().startsWith("₹4,250 on needs and wants across 1 expense."),
                sent.getFirst().body());
    }

    @Test
    void newCycleOnPayDayButNotForTheVeryFirstCycle() throws Exception {
        LocalDate today = LocalDate.now(clock);
        String first = registerUserAndGetToken();
        onboardUser(first, 5_000_000L, today.getDayOfMonth());
        String firstPhone = subscribe(first);
        String returning = registerUserAndGetToken();
        onboardUser(returning, 5_000_000L, today.getDayOfMonth());
        String returningPhone = subscribe(returning);
        BudgetSplit split = BudgetSplit.of(5_000_000L);
        jdbcTemplate.update("""
                INSERT INTO cycles (user_id, period_start, period_end, salary_paise, needs_paise, wants_paise, savings_paise)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, userId(returning), today.minusMonths(1), today.minusDays(1), 5_000_000L,
                split.needsPaise(), split.wantsPaise(), split.savingsPaise());

        reminders.runDue(at(today, 9, 30));
        assertEquals(List.of(), to(firstPhone));
        List<PushMessage> sent = to(returningPhone);
        assertEquals(1, sent.size());
        assertEquals("A new pay cycle starts today", sent.getFirst().title());
        assertEquals("₹25,000 for needs, ₹15,000 for wants and ₹10,000 to save. Did your salary change?",
                sent.getFirst().body());
    }

    @Test
    void payDayAlsoSaysWhatToPutAsideForGoals() throws Exception {
        LocalDate today = LocalDate.now(clock);
        String token = registerUserAndGetToken();
        onboardUser(token, 5_000_000L, today.getDayOfMonth());
        String phone = subscribe(token);
        BudgetSplit split = BudgetSplit.of(5_000_000L);
        jdbcTemplate.update("""
                INSERT INTO cycles (user_id, period_start, period_end, salary_paise, needs_paise, wants_paise, savings_paise)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, userId(token), today.minusMonths(1), today.minusDays(1), 5_000_000L,
                split.needsPaise(), split.wantsPaise(), split.savingsPaise());
        mockMvc.perform(post("/api/goals")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\": \"Goa trip\", \"targetPaise\": 4000000, \"targetDate\": \""
                                + today.plusMonths(5) + "\"}"))
                .andExpect(status().isCreated());
        long perCycle = goals.overview(userId(token)).perCyclePaise();

        reminders.runDue(at(today, 9, 30));
        assertEquals("₹25,000 for needs, ₹15,000 for wants and ₹10,000 to save. Did your salary change? Put aside "
                + Rupees.format(perCycle) + " for Goa trip.", to(phone).getFirst().body());
    }

    @Test
    void budgetAlertWhenAnExpenseCrossesEightyAndOneHundredPercent() throws Exception {
        String token = registerUserAndGetToken();
        // ₹10,000 salary: needs plan ₹5,000.
        onboardUser(token, 1_000_000L, LocalDate.now(clock).getDayOfMonth());
        String phone = subscribe(token);
        UUID rent = findCategoryIdByName(token, "Rent");

        logNeed(token, rent, 410_000);
        waitFor(phone, 1);
        assertEquals("Needs at 82% of the plan", to(phone).getFirst().title());
        assertTrue(to(phone).getFirst().url().startsWith("/expenses?type=NEED&from="));

        logNeed(token, rent, 100_000);
        waitFor(phone, 2);
        assertEquals("Needs are over plan", to(phone).get(1).title());
        assertTrue(to(phone).get(1).body().startsWith("₹100 more than planned"), to(phone).get(1).body());

        // Already past both lines this cycle: no more alerts.
        logNeed(token, rent, 1_000);
        Thread.sleep(1_000);
        assertEquals(2, to(phone).size());
    }

    @Test
    void categoryLimitAlertsAtEightyAndOneHundredPercentOfItsOwnLimit() throws Exception {
        String token = registerUserAndGetToken();
        // ₹1,00,000 salary: the wants plan (₹30,000) stays far away, so only Dining's limit speaks.
        onboardUser(token, 10_000_000L, LocalDate.now(clock).getDayOfMonth());
        String phone = subscribe(token);
        UUID dining = findCategoryIdByName(token, "Dining");
        mockMvc.perform(patch("/api/categories/" + dining).header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"limitPaise\": 300000}"))
                .andExpect(status().isOk());

        logNeed(token, dining, 250_000);
        waitFor(phone, 1);
        assertEquals("Dining at 83% of its limit", to(phone).getFirst().title());
        assertTrue(to(phone).getFirst().body().startsWith("₹2,500 of ₹3,000, with "), to(phone).getFirst().body());
        assertTrue(to(phone).getFirst().url().startsWith("/expenses?categoryId=" + dining + "&from="));

        logNeed(token, dining, 60_000);
        waitFor(phone, 2);
        assertEquals("Dining is over its limit", to(phone).get(1).title());
        assertTrue(to(phone).get(1).body().startsWith("₹100 more than its ₹3,000 limit"), to(phone).get(1).body());

        // Past both lines this cycle: nothing more.
        logNeed(token, dining, 1_000);
        Thread.sleep(1_000);
        assertEquals(2, to(phone).size());
    }

    @Test
    void goalMilestonesNotifyOncePerStep() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token, 10_000_000L, LocalDate.now(clock).getDayOfMonth());
        String phone = subscribe(token);
        String id = jsonMapper.readTree(mockMvc.perform(post("/api/goals")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\": \"Laptop\", \"targetPaise\": 10000000, \"targetDate\": \""
                                + LocalDate.now(clock).plusMonths(10) + "\"}"))
                .andReturn().getResponse().getContentAsString()).get("id").asText();

        addToGoal(token, id, 5_200_000);
        waitFor(phone, 1);
        assertEquals("Halfway to Laptop", to(phone).getFirst().title());
        assertEquals("₹52,000 of ₹1,00,000 saved.", to(phone).getFirst().body());
        assertEquals("/goals", to(phone).getFirst().url());

        // Out and back in across 50%: already told, nothing new. Then 100%.
        mockMvc.perform(post("/api/goals/" + id + "/withdraw").header(HttpHeaders.AUTHORIZATION, bearer(token))
                .contentType(MediaType.APPLICATION_JSON).content("{\"amountPaise\": 1000000}"));
        addToGoal(token, id, 1_000_000);
        addToGoal(token, id, 4_000_000);
        waitFor(phone, 2);
        assertEquals("Three quarters of the way to Laptop", to(phone).get(1).title());
        addToGoal(token, id, 2_000_000);
        waitFor(phone, 3);
        assertEquals("You reached Laptop", to(phone).get(2).title());
    }

    private void addToGoal(String token, String id, long paise) throws Exception {
        mockMvc.perform(post("/api/goals/" + id + "/add").header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON).content("{\"amountPaise\": " + paise + "}"))
                .andExpect(status().isOk());
    }

    // ---- helpers ----

    private static ZonedDateTime at(LocalDate date, int hour, int minute) {
        return date.atTime(hour, minute).atZone(INDIA);
    }

    private List<PushMessage> to(String endpoint) {
        return push.sent.stream().filter(s -> s.endpoint().equals(endpoint)).map(CapturingPushSender.Sent::message)
                .toList();
    }

    private long evening(String endpoint) {
        return titles(endpoint).stream().filter("Log today's spending?"::equals).count();
    }

    private List<String> titles(String endpoint) {
        return to(endpoint).stream().map(PushMessage::title).toList();
    }

    // Registers a phone the way the app does and returns its FCM token, which the capturing
    // sender records as the address of each notification.
    private String subscribe(String token) throws Exception {
        String device = "fcm-token-" + UUID.randomUUID();
        mockMvc.perform(post("/api/notifications/devices").header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"token\":\"" + device + "\"}"))
                .andExpect(status().isNoContent());
        return device;
    }

    private void logNeed(String token, UUID category, long paise) throws Exception {
        mockMvc.perform(post("/api/expenses").header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amountPaise\":" + paise + ",\"categoryId\":\"" + category + "\",\"description\":\"Rent\"}"))
                .andExpect(status().isCreated());
    }

    // Budget alerts go out on a background thread after the expense is saved.
    private void waitFor(String endpoint, int count) throws InterruptedException {
        for (int i = 0; i < 100 && to(endpoint).size() < count; i++) {
            Thread.sleep(50);
        }
        assertEquals(count, to(endpoint).size());
    }

    private UUID userId(String token) throws Exception {
        return UUID.fromString(jsonMapper.readTree(mockMvc.perform(get("/api/me")
                .header(HttpHeaders.AUTHORIZATION, bearer(token))).andReturn().getResponse().getContentAsString())
                .get("id").asText());
    }
}
