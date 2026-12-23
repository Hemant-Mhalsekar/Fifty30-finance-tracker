package com.financetracker;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Clock;
import java.time.LocalDate;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.UUID;

import org.hamcrest.Matchers;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.ResultActions;

import com.financetracker.cycle.BudgetSplit;
import com.financetracker.cycle.CycleCalculator;
import com.financetracker.cycle.CyclePeriod;

// The last cycle in a few lines (without AI here: every line comes from Fifty30's own numbers),
// and payments that look monthly offered as recurring payments.
class CycleSummaryAndSuggestionsIntegrationTest extends AbstractIntegrationTest {

    @Autowired
    private Clock clock;

    @Test
    void theLastFinishedCycleIsSummedUpAndWrittenAgainWhenItsNumbersChange() throws Exception {
        mockMvc.perform(get("/api/reports/last-cycle-summary")).andExpect(status().isUnauthorized());
        String token = registerUserAndGetToken();
        mockMvc.perform(get("/api/reports/last-cycle-summary").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isConflict());

        // ₹10,000 a cycle (₹5,000 needs, ₹3,000 wants), started two months ago.
        onboardUser(token, 1_000_000L, 25);
        UUID userId = userId(token);
        CyclePeriod old = CycleCalculator.containing(today().minusMonths(2), 25);
        BudgetSplit split = BudgetSplit.of(1_000_000L);
        jdbcTemplate.update("DELETE FROM cycles WHERE user_id = ?", userId);
        jdbcTemplate.update("""
                INSERT INTO cycles (user_id, period_start, period_end, salary_paise,
                                    needs_paise, wants_paise, savings_paise)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, userId, old.start(), old.end(), 1_000_000L,
                split.needsPaise(), split.wantsPaise(), split.savingsPaise());
        CyclePeriod current = CycleCalculator.containing(today(), 25);
        LocalDate lastDay = current.start().minusDays(1);

        // No expenses in the finished cycle yet: nothing to say.
        summary(token).andExpect(status().isOk())
                .andExpect(jsonPath("$.cycle").value(Matchers.nullValue()))
                .andExpect(jsonPath("$.lines.length()").value(0));

        logExpense(token, "Rent", 300_000L, null, "Rent", lastDay);
        logExpense(token, "Dining", 200_000L, null, "Swiggy", lastDay);
        logExpense(token, "Dining", 200_000L, null, "swiggy", lastDay);

        summary(token).andExpect(status().isOk())
                .andExpect(jsonPath("$.cycle.periodEnd").value(lastDay.toString()))
                .andExpect(jsonPath("$.usedAi").value(false))
                .andExpect(jsonPath("$.lines[0]").value("Saved ₹3,000 of the ₹10,000 income (30%)."))
                .andExpect(jsonPath("$.lines[1]").value("Wants: ₹4,000 spent, ₹1,000 over the ₹3,000 plan."))
                .andExpect(jsonPath("$.lines[2]").value("Biggest category: Dining, ₹4,000 (57% of needs and wants)."));
        summary(token).andExpect(jsonPath("$.lines[0]").value("Saved ₹3,000 of the ₹10,000 income (30%)."));
        assertEquals(1, jdbcTemplate.queryForObject(
                "SELECT count(*) FROM cycle_summaries WHERE user_id = ?", Integer.class, userId));

        // An expense added to that cycle later changes the numbers, so the lines are written again.
        logExpense(token, "Other", 100_000L, "NEED", "Doctor", lastDay);
        summary(token).andExpect(jsonPath("$.lines[0]").value("Saved ₹2,000 of the ₹10,000 income (20%)."));
    }

    @Test
    void paymentsThatLookMonthlyAreSuggestedUntilTheyAreRecurringOrDismissed() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);
        LocalDate day = today().minusDays(5);

        for (int months = 0; months < 3; months++) {
            LocalDate date = day.minusMonths(months);
            logExpense(token, "Dining", 64_900L, null, "Netflix", date);
            logExpense(token, "Dining", 11_900L, null, "Spotify", date.plusDays(1));
            // A different amount each time: not a fixed payment.
            logExpense(token, "Dining", 100_000L * (months + 1), null, "Gym", date);
        }
        // Every day: not a monthly payment.
        for (int d = 0; d < 5; d++) {
            logExpense(token, "Dining", 4_000L, null, "Chai", today().minusDays(d));
        }

        suggestions(token).andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(2))
                .andExpect(jsonPath("$[0].description").value("Netflix"))
                .andExpect(jsonPath("$[0].amountPaise").value(64_900))
                .andExpect(jsonPath("$[0].timesSeen").value(3))
                .andExpect(jsonPath("$[0].type").value("WANT"))
                .andExpect(jsonPath("$[0].categoryId").value(findCategoryIdByName(token, "Dining").toString()))
                .andExpect(jsonPath("$[1].description").value("Spotify"));

        // "Not a recurring payment" (any case) stops the suggestion.
        mockMvc.perform(post("/api/recurring-expenses/suggestions/dismiss")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(Map.of("description", " spotify "))))
                .andExpect(status().isNoContent());
        suggestions(token).andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].description").value("Netflix"));

        // Made recurring: no longer suggested.
        Map<String, Object> recurring = new LinkedHashMap<>();
        recurring.put("categoryId", findCategoryIdByName(token, "Dining").toString());
        recurring.put("amountPaise", 64_900);
        recurring.put("description", "Netflix");
        recurring.put("frequency", "MONTHLY");
        recurring.put("dayOfMonth", day.getDayOfMonth());
        mockMvc.perform(post("/api/recurring-expenses")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(recurring)))
                .andExpect(status().isCreated());
        suggestions(token).andExpect(jsonPath("$.length()").value(0));

        mockMvc.perform(post("/api/recurring-expenses/suggestions/dismiss")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(Map.of("description", " "))))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value("Description is required"));

        // Someone else's payments are never suggested.
        String other = registerUserAndGetToken();
        onboardUser(other);
        suggestions(other).andExpect(jsonPath("$.length()").value(0));
    }

    private ResultActions summary(String token) throws Exception {
        return mockMvc.perform(get("/api/reports/last-cycle-summary").header(HttpHeaders.AUTHORIZATION, bearer(token)));
    }

    private ResultActions suggestions(String token) throws Exception {
        return mockMvc.perform(get("/api/recurring-expenses/suggestions")
                .header(HttpHeaders.AUTHORIZATION, bearer(token)));
    }

    private LocalDate today() {
        return LocalDate.now(clock);
    }

    private UUID userId(String token) throws Exception {
        var result = mockMvc.perform(get("/api/me").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andReturn();
        return UUID.fromString(jsonMapper.readTree(result.getResponse().getContentAsString()).get("id").asText());
    }

    private void logExpense(String token, String category, long amountPaise, String type, String description,
            LocalDate date) throws Exception {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("amountPaise", amountPaise);
        body.put("categoryId", findCategoryIdByName(token, category).toString());
        body.put("description", description);
        if (type != null) {
            body.put("type", type);
        }
        body.put("expenseDate", date.toString());
        mockMvc.perform(post("/api/expenses")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(body)))
                .andExpect(status().isCreated());
    }
}
