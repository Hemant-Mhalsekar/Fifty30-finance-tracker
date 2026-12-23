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
        // Pay day 1: December (this one) to May is 6 cycles; ₹32,000 / 6 rounds up to whole rupees, ₹5,334.
        GoalView v = GoalService.view(goal(4_000_000, 800_000, LocalDate.of(2027, 5, 31)), TODAY, 1);
        assertEquals(3_200_000, v.remainingPaise());
        assertEquals(6, v.cyclesLeft());
        assertEquals(533_400, v.perCyclePaise());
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

    // Income ₹25,000, savings plan ₹5,000, wants plan ₹7,500.
    private static final GoalService.Budget BUDGET = new GoalService.Budget(2_500_000, 500_000, 750_000);

    private static List<GoalView> assessed(GoalService.Goal... goals) {
        return GoalService.assess(java.util.Arrays.stream(goals).map(g -> GoalService.view(g, TODAY, 1)).toList(),
                BUDGET.incomePaise(), BUDGET.savingsPaise(), BUDGET.wantsPaise(), TODAY, 1);
    }

    private static GoalService.Goal named(String name, long target, LocalDate date) {
        return new GoalService.Goal(UUID.randomUUID(), name, target, 0, date);
    }

    @Test
    void goalsAreJudgedAgainstIncomeWithTheSavingsPlanGoingToTheSoonestFirst() {
        // Hemant's case: ₹300 by 2 Jan fits; a ₹40,000 phone by 31 Jan needs ₹20,000 a cycle, 80% of income.
        List<GoalView> goals = assessed(named("Phone", 4_000_000, LocalDate.of(2027, 1, 31)),
                named("Bla", 30_000, LocalDate.of(2027, 1, 2)));
        GoalView phone = goals.get(0);
        GoalView bla = goals.get(1);
        assertEquals(GoalService.Fit.FITS, bla.fit());
        assertEquals(15_000, bla.fromSavingsPaise());
        assertEquals(GoalService.Fit.OUT_OF_REACH, phone.fit());
        assertEquals(2_000_000, phone.perCyclePaise());
        assertEquals(80, phone.incomePercent());
        assertEquals(485_000, phone.fromSavingsPaise());
        // ₹40,300 for both at ₹5,000 a cycle: 9 cycles, so the end of August.
        assertEquals(9, phone.realisticCycles());
        assertEquals(LocalDate.of(2027, 8, 31), phone.realisticDate());

        List<String> lines = GoalService.plainLines(List.of(bla, phone), BUDGET, OptionalLong.empty(), List.of());
        assertEquals(List.of(
                "Phone needs ₹20,000 a pay cycle by 31 Jan 2027, 80% of your ₹25,000 income: that isn't realistic.",
                "Extend the deadline to 31 Aug 2027: at your ₹5,000 savings plan, with higher-priority and sooner goals first, it adds up to ₹40,000 by then.",
                "Goals with higher priority or sooner dates come first; Phone gets what's left after them."), lines);
    }

    @Test
    void aCarOnASmallSalaryIsCalledALongTermGoal() {
        // ₹10 lakh at ₹5,000 a cycle: 200 cycles, about 17 years.
        GoalView car = assessed(named("Car", 100_000_000, LocalDate.of(2027, 12, 31))).getFirst();
        assertEquals(GoalService.Fit.OUT_OF_REACH, car.fit());
        assertEquals(200, car.realisticCycles());
        assertEquals(List.of(
                "Car needs ₹76,924 a pay cycle by 31 Dec 2027, 308% of your ₹25,000 income: that isn't realistic.",
                "At your ₹5,000 savings plan it's about 17 years away (31 Jul 2043): treat it as a long-term goal, or start with a smaller target."),
                GoalService.plainLines(List.of(car), BUDGET, OptionalLong.empty(), List.of()));
    }

    @Test
    void aStretchSaysHowMuchWouldComeOutOfWants() {
        // ₹36,000 over 6 cycles: ₹6,000 a cycle, ₹1,000 more than the savings plan.
        GoalView trip = assessed(named("Goa trip", 3_600_000, LocalDate.of(2027, 5, 31))).getFirst();
        assertEquals(GoalService.Fit.STRETCH, trip.fit());
        List<CategorySpend> wants = List.of(new CategorySpend(UUID.randomUUID(), "Dining", false, BudgetType.WANT,
                420_000, 12));
        assertEquals(List.of(
                "Goa trip needs ₹6,000 a pay cycle, more than your savings plan has for it: ₹1,000 would come out of wants.",
                "Extend the deadline to 31 Jul 2027: at your ₹5,000 savings plan, with higher-priority and sooner goals first, it adds up to ₹36,000 by then.",
                "Or spend ₹1,000 less on Dining (₹4,200 last cycle) to keep the date."),
                GoalService.plainLines(List.of(trip), BUDGET, OptionalLong.empty(), wants));

        GoalView small = assessed(named("Shoes", 600_000, LocalDate.of(2027, 5, 31))).getFirst();
        assertEquals(GoalService.Fit.FITS, small.fit());
        assertEquals(List.of(
                "Put aside ₹1,000 each pay cycle to reach Shoes by 31 May 2027: it fits in your ₹5,000 savings plan."),
                GoalService.plainLines(List.of(small), BUDGET, OptionalLong.empty(), wants));
    }

    @Test
    void aHighPriorityGoalGetsTheSavingsPlanBeforeASoonerOne() {
        GoalService.Goal soon = named("Shoes", 400_000, LocalDate.of(2027, 1, 31));
        GoalService.Goal laptop = new GoalService.Goal(UUID.randomUUID(), "Laptop", 3_000_000, 0,
                LocalDate.of(2027, 5, 31), GoalService.Priority.HIGH, null, null);
        List<GoalView> goals = assessed(soon, laptop);
        // The laptop (₹5,000 a cycle) takes the whole ₹5,000 plan; the shoes (₹2,000) come out of wants.
        assertEquals(500_000, goals.get(1).fromSavingsPaise());
        assertEquals(GoalService.Fit.FITS, goals.get(1).fit());
        assertEquals(0, goals.get(0).fromSavingsPaise());
        assertEquals(GoalService.Fit.STRETCH, goals.get(0).fit());
    }

    @Test
    void theTermFollowsTheDateUnlessChosenAndAPlanGivesADate() {
        assertEquals(GoalService.Horizon.SHORT, GoalService.view(named("Trip", 100_000, LocalDate.of(2027, 6, 1)), TODAY, 1).horizon());
        GoalView car = GoalService.view(named("Car", 100_000, LocalDate.of(2028, 6, 1)), TODAY, 1);
        assertEquals(GoalService.Horizon.LONG, car.horizon());
        assertEquals(false, car.horizonChosen());
        GoalView chosen = GoalService.view(new GoalService.Goal(UUID.randomUUID(), "Fund", 100_000, 0,
                LocalDate.of(2027, 6, 1), GoalService.Priority.LOW, GoalService.Horizon.LONG, null), TODAY, 1);
        assertEquals(GoalService.Horizon.LONG, chosen.horizon());
        assertEquals(true, chosen.horizonChosen());
        // ₹40,000 at ₹3,000 a cycle: 14 cycles from December, so the end of January 2028.
        GoalView planned = GoalService.view(new GoalService.Goal(UUID.randomUUID(), "Phone", 4_000_000, 0,
                LocalDate.of(2028, 6, 1), GoalService.Priority.MEDIUM, null, 300_000L), TODAY, 1);
        assertEquals(LocalDate.of(2028, 1, 31), planned.plannedDate());
    }
}
