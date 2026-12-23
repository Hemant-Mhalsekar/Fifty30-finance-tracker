package com.financetracker.goal;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Clock;
import java.time.Duration;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.UUID;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.common.BudgetType;
import com.financetracker.cycle.CycleCalculator;
import com.financetracker.cycle.CyclePeriod;
import com.financetracker.cycle.CycleRepository;
import com.financetracker.cycle.CycleService;
import com.financetracker.cycle.CycleView;
import com.financetracker.expense.CategorySpend;
import com.financetracker.expense.ExpenseRepository;
import com.financetracker.notification.Rupees;
import com.financetracker.ratelimit.RateLimitExceededException;
import com.financetracker.ratelimit.RateLimiter;
import com.financetracker.report.CycleHistoryItem;
import com.financetracker.report.CycleReportService;
import com.financetracker.report.CycleSummaryService;
import com.financetracker.smartadd.AiClient;
import com.financetracker.user.User;
import com.financetracker.user.UserRepository;

/**
 * Saving goals: "Goa trip, ₹40,000 by 31 May 2027". Fifty30 works out what to put aside each pay
 * cycle (what's left, split over the pay cycles until the date, this one included) and compares
 * all goals together with the savings plan and with what was actually saved lately. The coach's
 * few lines are worded by the AI from those numbers, with the same check as the cycle summary: a
 * number that isn't Fifty30's own throws the AI's answer away.
 */
@Service
public class GoalService {

    public enum Status { ACTIVE, DONE, PAST_DUE }

    /** A goal with its plan. perCyclePaise is what to put aside each pay cycle from this one on. */
    public record GoalView(UUID id, String name, long targetPaise, long savedPaise, LocalDate targetDate,
            long remainingPaise, int cyclesLeft, long perCyclePaise, int percent, Status status) {
    }

    /**
     * Every goal, what they need together each pay cycle, this cycle's savings plan, and the
     * average saved in the last finished cycles with expenses (null before there are any).
     */
    public record Overview(List<GoalView> goals, long perCyclePaise, long plannedSavingsPaise,
            Long averageSavedPaise) {
    }

    public record Coach(List<String> lines, boolean usedAi) {
    }

    record Goal(UUID id, String name, long targetPaise, long savedPaise, LocalDate targetDate) {
    }

    public static final int MAX_GOALS = 10;
    public static final int MAX_NAME = 60;
    public static final long MAX_PAISE = 10_000_000_000L;
    static final int MAX_YEARS = 30;
    // Finished cycles the "saved on average" looks at.
    static final int AVERAGE_CYCLES = 3;

    public static final String NAME_REQUIRED = "Name is required";
    public static final String NAME_LENGTH = "Name must be at most 60 characters";
    public static final String TARGET_RANGE = "Target must be between ₹0.01 and ₹10,00,00,000";
    public static final String SAVED_RANGE = "Saved so far must be between ₹0 and ₹10,00,00,000";
    public static final String DATE_REQUIRED = "Target date is required";
    public static final String DATE_FUTURE = "Target date must be after today";
    public static final String DATE_TOO_FAR = "Target date must be within 30 years";
    public static final String AMOUNT_RANGE = "Amount must be between ₹0.01 and ₹10,00,00,000";
    public static final String NOT_FOUND = "Goal not found";
    public static final String LIMIT = "Goal limit reached";
    public static final String NO_GOALS = "Add a goal first";

    private static final DateTimeFormatter DAY = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.ENGLISH);

    private final JdbcTemplate jdbc;
    private final CycleService cycleService;
    private final CycleRepository cycles;
    private final CycleReportService reports;
    private final ExpenseRepository expenses;
    private final UserRepository users;
    private final AiClient ai;
    private final RateLimiter limiter;
    private final Clock clock;
    private final int dailyLimit;

    public GoalService(JdbcTemplate jdbc, CycleService cycleService, CycleRepository cycles,
            CycleReportService reports, ExpenseRepository expenses, UserRepository users, AiClient ai,
            RateLimiter limiter, Clock clock, @Value("${app.ai.daily-limit}") int dailyLimit) {
        this.jdbc = jdbc;
        this.cycleService = cycleService;
        this.cycles = cycles;
        this.reports = reports;
        this.expenses = expenses;
        this.users = users;
        this.ai = ai;
        this.limiter = limiter;
        this.clock = clock;
        this.dailyLimit = dailyLimit;
    }

    // ---- reading ----

    public Overview overview(UUID userId) {
        CycleView current = cycleService.getCurrent(userId);
        int payDay = payDay(userId);
        List<GoalView> goals = goals(userId).stream().map(g -> view(g, today(), payDay)).toList();
        long needed = goals.stream().mapToLong(GoalView::perCyclePaise).sum();
        OptionalLong average = averageSaved(userId, current);
        return new Overview(goals, needed, current.savingsPaise(),
                average.isPresent() ? Long.valueOf(average.getAsLong()) : null);
    }

    /** The plan for one goal: what's left, split over the pay cycles until its date. */
    static GoalView view(Goal g, LocalDate today, int payDay) {
        long remaining = Math.max(0, g.targetPaise() - g.savedPaise());
        int left = cyclesLeft(today, g.targetDate(), payDay);
        Status status = remaining == 0 ? Status.DONE : g.targetDate().isBefore(today) ? Status.PAST_DUE : Status.ACTIVE;
        // Whole rupees, rounded up: "put aside ₹5,334", never "₹5,333.34".
        long perCycle = status == Status.ACTIVE ? ((remaining + left - 1) / left + 99) / 100 * 100
                : status == Status.PAST_DUE ? remaining : 0;
        int percent = (int) Math.min(100, g.savedPaise() * 100 / g.targetPaise());
        return new GoalView(g.id(), g.name(), g.targetPaise(), g.savedPaise(), g.targetDate(), remaining,
                status == Status.ACTIVE ? left : 0, perCycle, percent, status);
    }

    /** Pay cycles from the one containing today up to the one containing the date (at least 1). */
    static int cyclesLeft(LocalDate today, LocalDate target, int payDay) {
        CyclePeriod period = CycleCalculator.containing(today, payDay);
        int count = 0;
        while (!period.start().isAfter(target) && count < 12 * MAX_YEARS + 1) {
            count++;
            period = CycleCalculator.nextAfter(period, payDay);
        }
        return Math.max(1, count);
    }

    // ---- changing ----

    public GoalView create(UUID userId, String name, Long targetPaise, Long savedPaise, LocalDate targetDate) {
        cycleService.getCurrent(userId);
        Goal fields = validate(null, name, targetPaise, savedPaise, targetDate);
        Integer count = jdbc.queryForObject("select count(*) from saving_goals where user_id = ?", Integer.class, userId);
        if (count != null && count >= MAX_GOALS) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, LIMIT);
        }
        UUID id = jdbc.queryForObject("""
                insert into saving_goals (user_id, name, target_paise, saved_paise, target_date)
                values (?, ?, ?, ?, ?) returning id
                """, UUID.class, userId, fields.name(), fields.targetPaise(), fields.savedPaise(), fields.targetDate());
        return view(new Goal(id, fields.name(), fields.targetPaise(), fields.savedPaise(), fields.targetDate()),
                today(), payDay(userId));
    }

    public GoalView update(UUID userId, UUID id, String name, Long targetPaise, Long savedPaise, LocalDate targetDate) {
        Goal fields = validate(id, name, targetPaise, savedPaise, targetDate);
        int changed = jdbc.update("""
                update saving_goals set name = ?, target_paise = ?, saved_paise = ?, target_date = ?
                where id = ? and user_id = ?
                """, fields.name(), fields.targetPaise(), fields.savedPaise(), fields.targetDate(), id, userId);
        if (changed == 0) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND);
        }
        return view(fields, today(), payDay(userId));
    }

    /** "Put money aside": adds to what's saved (never past the limit). */
    public GoalView add(UUID userId, UUID id, Long amountPaise) {
        if (amountPaise == null || amountPaise < 1 || amountPaise > MAX_PAISE) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, AMOUNT_RANGE);
        }
        int changed = jdbc.update("""
                update saving_goals set saved_paise = least(saved_paise + ?, ?) where id = ? and user_id = ?
                """, amountPaise, MAX_PAISE, id, userId);
        if (changed == 0) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND);
        }
        return view(find(userId, id), today(), payDay(userId));
    }

    public void delete(UUID userId, UUID id) {
        if (jdbc.update("delete from saving_goals where id = ? and user_id = ?", id, userId) == 0) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND);
        }
    }

    private Goal validate(UUID id, String name, Long targetPaise, Long savedPaise, LocalDate targetDate) {
        String n = name == null ? "" : name.strip().replaceAll("\\s+", " ");
        if (n.isEmpty()) {
            throw bad(NAME_REQUIRED);
        }
        if (n.length() > MAX_NAME) {
            throw bad(NAME_LENGTH);
        }
        if (targetPaise == null || targetPaise < 1 || targetPaise > MAX_PAISE) {
            throw bad(TARGET_RANGE);
        }
        long saved = savedPaise == null ? 0 : savedPaise;
        if (saved < 0 || saved > MAX_PAISE) {
            throw bad(SAVED_RANGE);
        }
        if (targetDate == null) {
            throw bad(DATE_REQUIRED);
        }
        // A new goal needs a future date; an old one may keep a date that has passed.
        if (id == null && !targetDate.isAfter(today())) {
            throw bad(DATE_FUTURE);
        }
        if (targetDate.isAfter(today().plusYears(MAX_YEARS))) {
            throw bad(DATE_TOO_FAR);
        }
        return new Goal(id, n, targetPaise, saved, targetDate);
    }

    // ---- the coach ----

    /** Two or three lines on how to reach the goals, from Fifty30's numbers; worded by the AI when it's on. */
    public Coach coach(UUID userId) {
        CycleView current = cycleService.getCurrent(userId);
        int payDay = payDay(userId);
        List<GoalView> goals = goals(userId).stream()
                .map(g -> view(g, today(), payDay))
                .filter(g -> g.status() != Status.DONE)
                .toList();
        if (goals.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, NO_GOALS);
        }
        OptionalLong average = averageSaved(userId, current);
        List<CategorySpend> wants = lastCycleWants(userId, current);
        List<String> facts = facts(goals, current.savingsPaise(), average, wants);
        List<String> plain = plainLines(goals, current.savingsPaise(), average, wants);
        if (ai.isEnabled() && allowAi(userId)) {
            String system = """
                    You coach a person towards their saving goals in an Indian budgeting app.
                    Write exactly 3 short lines, each under 110 characters, one per line, nothing else.
                    Use only the facts given. Copy every amount exactly as written; never calculate,
                    round or invent a number or a date. Be warm and specific: what to put aside each pay
                    cycle, whether it fits what they've been saving, and which want to trim if it doesn't.
                    No greetings, no emojis, no bullet points.""";
            Optional<List<String>> written = ai.complete(system, String.join("\n", facts), 300)
                    .flatMap(answer -> CycleSummaryService.checked(answer, facts));
            if (written.isPresent()) {
                return new Coach(written.get(), true);
            }
        }
        return new Coach(plain, false);
    }

    static List<String> facts(List<GoalView> goals, long plan, OptionalLong average, List<CategorySpend> wants) {
        List<String> facts = new ArrayList<>();
        long needed = 0;
        for (GoalView g : goals) {
            needed += g.perCyclePaise();
            facts.add(g.status() == Status.PAST_DUE
                    ? "Goal \"%s\": %s target, date %s has passed, %s still to go.".formatted(g.name(),
                            rupees(g.targetPaise()), g.targetDate().format(DAY), rupees(g.remainingPaise()))
                    : "Goal \"%s\": %s by %s, %s saved so far, %s to go: %s each pay cycle for %d %s.".formatted(
                            g.name(), rupees(g.targetPaise()), g.targetDate().format(DAY), rupees(g.savedPaise()),
                            rupees(g.remainingPaise()), rupees(g.perCyclePaise()), g.cyclesLeft(),
                            g.cyclesLeft() == 1 ? "cycle" : "cycles"));
        }
        if (goals.size() > 1) {
            facts.add("All goals together need %s each pay cycle.".formatted(rupees(needed)));
        }
        facts.add("Savings plan this pay cycle: %s.".formatted(rupees(plan)));
        if (average.isPresent()) {
            facts.add("Actually saved on average in recent finished pay cycles: %s.".formatted(rupees(average.getAsLong())));
            long gap = needed - average.getAsLong();
            facts.add(gap > 0 ? "Short by %s each pay cycle compared with what was actually saved.".formatted(rupees(gap))
                    : "That fits within what was actually saved, with %s to spare.".formatted(rupees(-gap)));
        }
        if (!wants.isEmpty()) {
            facts.add("Biggest wants last pay cycle: " + String.join(", ", wants.stream()
                    .map(c -> c.name() + " " + rupees(c.spentPaise())).toList()) + ".");
        }
        return List.copyOf(facts);
    }

    static List<String> plainLines(List<GoalView> goals, long plan, OptionalLong average, List<CategorySpend> wants) {
        long needed = goals.stream().mapToLong(GoalView::perCyclePaise).sum();
        List<String> lines = new ArrayList<>();
        if (goals.size() == 1) {
            GoalView g = goals.getFirst();
            lines.add(g.status() == Status.PAST_DUE
                    ? "%s's date has passed with %s to go: pick a new date or put it aside this cycle.".formatted(
                            g.name(), rupees(g.remainingPaise()))
                    : "Put aside %s each pay cycle to reach %s by %s.".formatted(rupees(g.perCyclePaise()), g.name(),
                            g.targetDate().format(DAY)));
        } else {
            lines.add("Your goals need %s each pay cycle together.".formatted(rupees(needed)));
        }
        long base = average.isPresent() ? average.getAsLong() : plan;
        String what = average.isPresent() ? "you've saved on average lately" : "in your savings plan";
        long gap = needed - base;
        lines.add(gap <= 0 ? "That fits within the %s %s.".formatted(rupees(base), what)
                : "That's %s more than the %s %s.".formatted(rupees(gap), rupees(base), what));
        if (gap > 0 && !wants.isEmpty()) {
            CategorySpend top = wants.getFirst();
            lines.add("Spending %s less on %s (%s last cycle) would %s.".formatted(
                    rupees(Math.min(gap, top.spentPaise())), top.name(), rupees(top.spentPaise()),
                    gap <= top.spentPaise() ? "close the gap" : "get you part of the way"));
        }
        return List.copyOf(lines);
    }

    // ---- helpers ----

    private List<Goal> goals(UUID userId) {
        return jdbc.query("""
                select id, name, target_paise, saved_paise, target_date from saving_goals
                where user_id = ? order by target_date, created_at
                """, GoalService::goal, userId);
    }

    private Goal find(UUID userId, UUID id) {
        return jdbc.query("""
                select id, name, target_paise, saved_paise, target_date from saving_goals
                where id = ? and user_id = ?
                """, GoalService::goal, id, userId).stream().findFirst()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND));
    }

    private static Goal goal(ResultSet rs, int row) throws SQLException {
        return new Goal(rs.getObject("id", UUID.class), rs.getString("name"), rs.getLong("target_paise"),
                rs.getLong("saved_paise"), rs.getObject("target_date", LocalDate.class));
    }

    private OptionalLong averageSaved(UUID userId, CycleView current) {
        var finished = cycles.findContaining(userId, current.periodStart().minusDays(1));
        if (finished.isEmpty()) {
            return OptionalLong.empty();
        }
        List<CycleHistoryItem> counted = reports.history(userId, finished.get().getPeriodStart(), AVERAGE_CYCLES)
                .stream().filter(c -> c.expenseCount() > 0).toList();
        if (counted.isEmpty()) {
            return OptionalLong.empty();
        }
        return OptionalLong.of(Math.round(counted.stream().mapToLong(CycleHistoryItem::savedPaise).average().orElse(0)));
    }

    private List<CategorySpend> lastCycleWants(UUID userId, CycleView current) {
        var finished = cycles.findContaining(userId, current.periodStart().minusDays(1));
        if (finished.isEmpty()) {
            return List.of();
        }
        return expenses.sumByCategory(userId, finished.get().getPeriodStart(), finished.get().getPeriodEnd()).stream()
                .filter(c -> c.type() == BudgetType.WANT)
                .limit(3)
                .toList();
    }

    private int payDay(UUID userId) {
        return users.findById(userId).map(User::getPayDay).map(Short::intValue)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.CONFLICT, "Complete setup first"));
    }

    private boolean allowAi(UUID userId) {
        try {
            limiter.consume("ai-user", userId.toString(), dailyLimit, Duration.ofDays(1));
            return true;
        } catch (RateLimitExceededException e) {
            return false;
        }
    }

    private LocalDate today() {
        return LocalDate.now(clock);
    }

    private static ResponseStatusException bad(String message) {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, message);
    }

    private static String rupees(long paise) {
        return Rupees.format(paise);
    }
}
