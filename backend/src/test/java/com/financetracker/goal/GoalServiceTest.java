package com.financetracker.goal;

import static org.junit.jupiter.api.Assertions.assertEquals;

import java.time.LocalDate;
import java.util.List;
import java.util.OptionalLong;
import java.util.UUID;

import org.junit.jupiter.api.Test;

import com.financetracker.common.BudgetType;
import com.financetracker.expense.CategorySpend;
import com.financetracker.goal.GoalService.GoalView;
import com.financetracker.goal.GoalService.Status;

// What to put aside each pay cycle: what's left over the cycles until the date, this one included.
class GoalServiceTest {

    private static final LocalDate TODAY = LocalDate.of(2026, 12, 22);

    private static GoalService.Goal goal(long target, long saved, LocalDate date) {
        return new GoalService.Goal(UUID.randomUUID(), "Goa trip", target, saved, date);
    }

    @Test
    void splitsWhatIsLeftOverThePayCyclesUntilTheDate() {
        // Pay day 1: December (this one) to May is 6 cycles; ₹32,000 / 6 rounds up to ₹5,333.34.
        GoalView v = GoalService.view(goal(4_000_000, 800_000, LocalDate.of(2027, 5, 31)), TODAY, 1);
        assertEquals(3_200_000, v.remainingPaise());
        assertEquals(6, v.cyclesLeft());
        assertEquals(533_334, v.perCyclePaise());
        assertEquals(20, v.percent());
        assertEquals(Status.ACTIVE, v.status());

        // Pay day 25: the cycle from 25 Nov holds today; up to the one starting 25 May is 7.
        assertEquals(7, GoalService.cyclesLeft(TODAY, LocalDate.of(2027, 5, 31), 25));
        // A date inside this cycle: everything this cycle.
        assertEquals(1, GoalService.cyclesLeft(TODAY, LocalDate.of(2026, 12, 30), 1));
    }

    @Test
    void aReachedGoalNeedsNothingAndAPassedDateNeedsEverythingLeft() {
        GoalView done = GoalService.view(goal(100_000, 150_000, LocalDate.of(2027, 1, 31)), TODAY, 1);
        assertEquals(Status.DONE, done.status());
        assertEquals(0, done.perCyclePaise());
        assertEquals(100, done.percent());

        GoalView late = GoalService.view(goal(100_000, 40_000, LocalDate.of(2026, 12, 1)), TODAY, 1);
        assertEquals(Status.PAST_DUE, late.status());
        assertEquals(60_000, late.perCyclePaise());
        assertEquals(0, late.cyclesLeft());
    }

    @Test
    void plainLinesCompareWithWhatWasSavedAndPointAtTheBiggestWant() {
        GoalView v = GoalService.view(goal(4_000_000, 800_000, LocalDate.of(2027, 5, 31)), TODAY, 1);
        List<CategorySpend> wants = List.of(new CategorySpend(UUID.randomUUID(), "Dining", false, BudgetType.WANT,
                420_000, 12));
        assertEquals(List.of(
                "Put aside ₹5,333.34 each pay cycle to reach Goa trip by 31 May 2027.",
                "That's ₹1,333.34 more than the ₹4,000 you've saved on average lately.",
                "Spending ₹1,333.34 less on Dining (₹4,200 last cycle) would close the gap."),
                GoalService.plainLines(List.of(v), 1_700_000, OptionalLong.of(400_000), wants));
        assertEquals(List.of(
                "Put aside ₹5,333.34 each pay cycle to reach Goa trip by 31 May 2027.",
                "That fits within the ₹17,000 in your savings plan."),
                GoalService.plainLines(List.of(v), 1_700_000, OptionalLong.empty(), wants));
    }
}
