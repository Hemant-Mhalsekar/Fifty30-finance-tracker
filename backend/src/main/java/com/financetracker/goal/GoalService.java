package com.financetracker.goal;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Clock;
import java.time.Duration;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.UUID;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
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

    /** DONE: the target is saved, or it was marked bought. DROPPED: given up for now, kept to restore. */
    public enum Status { ACTIVE, DONE, PAST_DUE, DROPPED }

    /**
     * Whether the goal is realistic on this income: FITS in the savings plan (after goals due
     * earlier), a STRETCH (the rest would come out of wants, up to half of them), or OUT_OF_REACH.
     */
    public enum Fit { FITS, STRETCH, OUT_OF_REACH }

    /** Which goals get the savings plan first (then the sooner date). */
    public enum Priority { HIGH, MEDIUM, LOW }

    /** Short term (within a year) or long term; worked out from the date unless the person chose. */
    public enum Horizon { SHORT, LONG }

    /**
     * A goal with its plan. perCyclePaise is what to put aside each pay cycle from this one on to
     * make the date. fit, incomePercent (perCyclePaise as a share of income), fromSavingsPaise (what
     * the savings plan has left for it after goals due earlier) and realisticDate (when it's
     * reached putting the savings plan into goals in date order; null if never or 50+ years) say
     * whether that's realistic. All null or 0 for a reached goal.
     */
    public record GoalView(UUID id, String name, long targetPaise, long savedPaise, LocalDate targetDate,
            long remainingPaise, int cyclesLeft, long perCyclePaise, int percent, Status status, Fit fit,
            int incomePercent, long fromSavingsPaise, LocalDate realisticDate, int realisticCycles,
            Priority priority, Horizon horizon, boolean horizonChosen, Long plannedPaise, LocalDate plannedDate,
            OffsetDateTime droppedAt, OffsetDateTime completedAt) {

        GoalView assessed(Fit fit, int incomePercent, long fromSavings, LocalDate realisticDate, int realisticCycles) {
            return new GoalView(id, name, targetPaise, savedPaise, targetDate, remainingPaise, cyclesLeft,
                    perCyclePaise, percent, status, fit, incomePercent, fromSavings, realisticDate, realisticCycles,
                    priority, horizon, horizonChosen, plannedPaise, plannedDate, droppedAt, completedAt);
        }

        /** Still being saved for: not reached, bought or dropped. */
        boolean open() {
            return status == Status.ACTIVE || status == Status.PAST_DUE;
        }
    }

    /**
     * Every goal, what they need together each pay cycle, this cycle's savings plan, and the
     * average saved in the last finished cycles with expenses (null before there are any).
     */
    public record Overview(List<GoalView> goals, long perCyclePaise, long plannedSavingsPaise,
            Long averageSavedPaise, long incomePaise, long wantsPlanPaise) {
    }

    public record Coach(List<String> lines, boolean usedAi) {
    }

    /**
     * One line of a goal's history: START (saved when it was made), ADD ("Put aside"), EDIT
     * (changed by hand) or WITHDRAW (taken out, negative).
     */
    public record Contribution(long amountPaise, String kind, OffsetDateTime createdAt) {
    }

    /** What "Put aside across goals" put into each goal. */
    public record Split(UUID id, String name, long amountPaise) {
    }

    public record SplitResult(List<Split> added, Overview overview) {
    }

    record Goal(UUID id, String name, long targetPaise, long savedPaise, LocalDate targetDate, Priority priority,
            Horizon horizon, Long plannedPaise, OffsetDateTime droppedAt, OffsetDateTime completedAt) {

        Goal(UUID id, String name, long targetPaise, long savedPaise, LocalDate targetDate) {
            this(id, name, targetPaise, savedPaise, targetDate, Priority.MEDIUM, null, null);
        }

        Goal(UUID id, String name, long targetPaise, long savedPaise, LocalDate targetDate, Priority priority,
                Horizon horizon, Long plannedPaise) {
            this(id, name, targetPaise, savedPaise, targetDate, priority, horizon, plannedPaise, null, null);
        }
    }

    /** What a form sends. targetDate may be left out when plannedPaise is given. */
    public record Fields(String name, Long targetPaise, Long savedPaise, LocalDate targetDate, String priority,
            String horizon, Long plannedPaise) {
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
    public static final String DATE_REQUIRED = "Choose a date, or how much you can put aside each cycle";
    public static final String PLANNED_RANGE = "Each cycle must be between ₹0.01 and ₹10,00,00,000";
    public static final String PLAN_TOO_SLOW = "At that amount it would take more than 30 years";
    public static final String PRIORITY_VALUES = "Priority must be HIGH, MEDIUM or LOW";
    public static final String HORIZON_VALUES = "Term must be SHORT or LONG";
    public static final String DATE_FUTURE = "Target date must be after today";
    public static final String DATE_TOO_FAR = "Target date must be within 30 years";
    public static final String AMOUNT_RANGE = "Amount must be between ₹0.01 and ₹10,00,00,000";
    public static final String NOT_FOUND = "Goal not found";
    public static final String LIMIT = "Goal limit reached";
    public static final String NO_GOALS = "Add a goal first";
    public static final String DROPPED = "This goal is dropped. Restore it first";
    public static final String WITHDRAW_TOO_MUCH = "That is more than this goal has saved";
    public static final String NOTHING_TO_SPLIT = "No goal is waiting for money";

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
    private final ApplicationEventPublisher events;

    public GoalService(JdbcTemplate jdbc, CycleService cycleService, CycleRepository cycles,
            CycleReportService reports, ExpenseRepository expenses, UserRepository users, AiClient ai,
            RateLimiter limiter, Clock clock, @Value("${app.ai.daily-limit}") int dailyLimit,
            ApplicationEventPublisher events) {
        this.events = events;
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
        List<GoalView> goals = assess(goals(userId).stream().map(g -> view(g, today(), payDay)).toList(),
                current.incomePaise(), current.savingsPaise(), current.wantsPaise(), today(), payDay);
        long needed = goals.stream().mapToLong(GoalView::perCyclePaise).sum();
        OptionalLong average = averageSaved(userId, current);
        return new Overview(goals, needed, current.savingsPaise(),
                average.isPresent() ? Long.valueOf(average.getAsLong()) : null, current.incomePaise(),
                current.wantsPaise());
    }

    /** The order the savings plan goes to goals: higher priority first, then the sooner date. */
    static final java.util.Comparator<GoalView> FIRST = java.util.Comparator
            .comparing((GoalView g) -> g.priority() == null ? Priority.MEDIUM : g.priority())
            .thenComparing(GoalView::targetDate);

    // More than this many pay cycles away isn't a date worth showing.
    static final int MAX_REALISTIC_CYCLES = 600;

    /**
     * Whether each goal is realistic on this income. The savings plan goes to goals in date order
     * (the soonest first): a goal FITS if what's left of it covers the goal, is a STRETCH if half
     * the wants plan would cover the rest, and is OUT_OF_REACH otherwise. Its realistic date is
     * when it's reached that way: everything left on it and on the goals before it, at the savings
     * plan a cycle.
     */
    static List<GoalView> assess(List<GoalView> goals, long income, long plan, long wantsPlan, LocalDate today,
            int payDay) {
        List<GoalView> order = goals.stream()
                .filter(GoalView::open)
                .sorted(FIRST)
                .toList();
        java.util.Map<UUID, GoalView> done = new java.util.HashMap<>();
        long left = Math.max(0, plan);
        long before = 0;
        for (GoalView g : order) {
            long fromSavings = Math.min(g.perCyclePaise(), left);
            left -= fromSavings;
            Fit fit = g.perCyclePaise() <= fromSavings ? Fit.FITS
                    : g.perCyclePaise() <= fromSavings + wantsPlan / 2 ? Fit.STRETCH
                    : Fit.OUT_OF_REACH;
            before += g.remainingPaise();
            int cycles = plan > 0 ? (int) Math.min(Integer.MAX_VALUE, (before + plan - 1) / plan) : 0;
            LocalDate realistic = cycles > 0 && cycles <= MAX_REALISTIC_CYCLES ? endOfCycle(today, cycles, payDay) : null;
            int share = income > 0 ? (int) Math.round(g.perCyclePaise() * 100.0 / income) : 0;
            done.put(g.id(), g.assessed(fit, share, fromSavings, realistic,
                    cycles <= MAX_REALISTIC_CYCLES ? cycles : 0));
        }
        return goals.stream().map(g -> done.getOrDefault(g.id(), g)).toList();
    }

    /** The last day of the cycles-th pay cycle from the one containing today (1 = this one). */
    static LocalDate endOfCycle(LocalDate today, int cycles, int payDay) {
        CyclePeriod period = CycleCalculator.containing(today, payDay);
        for (int i = 1; i < cycles; i++) {
            period = CycleCalculator.nextAfter(period, payDay);
        }
        return period.end();
    }

    /** The plan for one goal: what's left, split over the pay cycles until its date. */
    static GoalView view(Goal g, LocalDate today, int payDay) {
        long remaining = Math.max(0, g.targetPaise() - g.savedPaise());
        int left = cyclesLeft(today, g.targetDate(), payDay);
        Status status = g.droppedAt() != null ? Status.DROPPED
                : remaining == 0 || g.completedAt() != null ? Status.DONE
                : g.targetDate().isBefore(today) ? Status.PAST_DUE : Status.ACTIVE;
        // Whole rupees, rounded up: "put aside ₹5,334", never "₹5,333.34".
        long perCycle = status == Status.ACTIVE ? ((remaining + left - 1) / left + 99) / 100 * 100
                : status == Status.PAST_DUE ? remaining : 0;
        int percent = (int) Math.min(100, g.savedPaise() * 100 / g.targetPaise());
        Horizon horizon = g.horizon() != null ? g.horizon()
                : g.targetDate().isAfter(today.plusYears(1)) ? Horizon.LONG : Horizon.SHORT;
        LocalDate planned = null;
        if (g.plannedPaise() != null && remaining > 0 && (status == Status.ACTIVE || status == Status.PAST_DUE)) {
            long cycles = (remaining + g.plannedPaise() - 1) / g.plannedPaise();
            planned = cycles <= MAX_REALISTIC_CYCLES ? endOfCycle(today, (int) cycles, payDay) : null;
        }
        return new GoalView(g.id(), g.name(), g.targetPaise(), g.savedPaise(), g.targetDate(), remaining,
                status == Status.ACTIVE ? left : 0, perCycle, percent, status, null, 0, 0, null, 0,
                g.priority(), horizon, g.horizon() != null, g.plannedPaise(), planned, g.droppedAt(), g.completedAt());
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

    @Transactional
    public GoalView create(UUID userId, Fields f) {
        cycleService.getCurrent(userId);
        Goal fields = validate(userId, null, f);
        // Dropped and bought goals don't count: they are kept for the record.
        Integer count = jdbc.queryForObject("select count(*) from saving_goals where user_id = ? and dropped_at is null"
                + " and completed_at is null", Integer.class, userId);
        if (count != null && count >= MAX_GOALS) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, LIMIT);
        }
        UUID id = jdbc.queryForObject("""
                insert into saving_goals (user_id, name, target_paise, saved_paise, target_date, priority, horizon,
                                          planned_paise)
                values (?, ?, ?, ?, ?, ?, ?, ?) returning id
                """, UUID.class, userId, fields.name(), fields.targetPaise(), fields.savedPaise(), fields.targetDate(),
                fields.priority().name(), fields.horizon() == null ? null : fields.horizon().name(), fields.plannedPaise());
        record(id, fields.savedPaise(), "START");
        return assessedOne(userId, id);
    }

    @Transactional
    public GoalView update(UUID userId, UUID id, Fields f) {
        Goal fields = validate(userId, id, f);
        Long before = savedNow(userId, id);
        int changed = jdbc.update("""
                update saving_goals set name = ?, target_paise = ?, saved_paise = ?, target_date = ?, priority = ?,
                       horizon = ?, planned_paise = ?
                where id = ? and user_id = ?
                """, fields.name(), fields.targetPaise(), fields.savedPaise(), fields.targetDate(),
                fields.priority().name(), fields.horizon() == null ? null : fields.horizon().name(), fields.plannedPaise(),
                id, userId);
        if (changed == 0 || before == null) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND);
        }
        record(id, fields.savedPaise() - before, "EDIT");
        milestone(userId, find(userId, id), before, fields.savedPaise());
        return assessedOne(userId, id);
    }

    /**
     * The form's live check: the goal as it would be, judged together with the person's other
     * goals (without the one being edited, if id is given). Nothing is saved.
     */
    public GoalView preview(UUID userId, UUID id, Fields f) {
        CycleView current = cycleService.getCurrent(userId);
        int payDay = payDay(userId);
        Goal draft = validate(userId, id, f);
        UUID draftId = id != null ? id : new UUID(0, 0);
        Goal asIs = new Goal(draftId, draft.name(), draft.targetPaise(), draft.savedPaise(), draft.targetDate(),
                draft.priority(), draft.horizon(), draft.plannedPaise());
        List<GoalView> all = new ArrayList<>(goals(userId).stream()
                .filter(g -> !g.id().equals(draftId))
                .map(g -> view(g, today(), payDay))
                .toList());
        all.add(view(asIs, today(), payDay));
        return assess(all, current.incomePaise(), current.savingsPaise(), current.wantsPaise(), today(), payDay)
                .stream().filter(g -> g.id().equals(draftId)).findFirst().orElseThrow();
    }

    /** "Put money aside": adds to what's saved (never past the limit). */
    @Transactional
    public GoalView add(UUID userId, UUID id, Long amountPaise) {
        if (amountPaise == null || amountPaise < 1 || amountPaise > MAX_PAISE) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, AMOUNT_RANGE);
        }
        Long before = savedNow(userId, id);
        if (before == null) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND);
        }
        Goal goal = find(userId, id);
        if (goal.droppedAt() != null) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, DROPPED);
        }
        long after = Math.min(before + amountPaise, MAX_PAISE);
        jdbc.update("update saving_goals set saved_paise = ? where id = ? and user_id = ?", after, id, userId);
        // What really went in: never past the limit.
        record(id, after - before, "ADD");
        milestone(userId, goal, before, after);
        return assessedOne(userId, id);
    }

    /** Takes money out of a goal again ("I needed it"): never more than it has. */
    @Transactional
    public GoalView withdraw(UUID userId, UUID id, Long amountPaise) {
        if (amountPaise == null || amountPaise < 1 || amountPaise > MAX_PAISE) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, AMOUNT_RANGE);
        }
        Long before = savedNow(userId, id);
        if (before == null) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND);
        }
        if (amountPaise > before) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, WITHDRAW_TOO_MUCH);
        }
        jdbc.update("update saving_goals set saved_paise = ? where id = ? and user_id = ?", before - amountPaise, id,
                userId);
        record(id, -amountPaise, "WITHDRAW");
        return assessedOne(userId, id);
    }

    /** Gives a goal up for now: it leaves the plan but keeps its money and history, to restore later. */
    @Transactional
    public GoalView drop(UUID userId, UUID id) {
        return setTime(userId, id, "dropped_at = now()");
    }

    /** "Bought it": done, with today's date, even if less was saved than planned. */
    @Transactional
    public GoalView bought(UUID userId, UUID id) {
        return setTime(userId, id, "completed_at = now(), dropped_at = null");
    }

    /** Back into the plan: undoes Drop and "Bought it". */
    @Transactional
    public GoalView restore(UUID userId, UUID id) {
        Goal goal = find(userId, id);
        if (goal.droppedAt() == null && goal.completedAt() == null) {
            return assessedOne(userId, id);
        }
        Integer open = jdbc.queryForObject("select count(*) from saving_goals where user_id = ? and dropped_at is null"
                + " and completed_at is null", Integer.class, userId);
        if (open != null && open >= MAX_GOALS) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, LIMIT);
        }
        return setTime(userId, id, "dropped_at = null, completed_at = null");
    }

    // The column assignments are fixed strings from this class, never input.
    private GoalView setTime(UUID userId, UUID id, String assignments) {
        if (jdbc.update("update saving_goals set " + assignments + " where id = ? and user_id = ?", id, userId) == 0) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND);
        }
        return assessedOne(userId, id);
    }

    /**
     * Pay day: puts an amount aside across the open goals in plan order (higher priority, then the
     * sooner date), each up to what it needs this cycle, and records each one in its history.
     */
    @Transactional
    public SplitResult putAsideAll(UUID userId, Long amountPaise) {
        if (amountPaise == null || amountPaise < 1 || amountPaise > MAX_PAISE) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, AMOUNT_RANGE);
        }
        List<GoalView> order = overview(userId).goals().stream()
                .filter(g -> g.open() && g.perCyclePaise() > 0)
                .sorted(FIRST)
                .toList();
        if (order.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, NOTHING_TO_SPLIT);
        }
        List<Split> added = new ArrayList<>();
        long left = amountPaise;
        for (GoalView g : order) {
            long share = Math.min(Math.min(g.perCyclePaise(), g.remainingPaise()), left);
            if (share <= 0) {
                break;
            }
            Long before = savedNow(userId, g.id());
            if (before == null) {
                continue;
            }
            jdbc.update("update saving_goals set saved_paise = ? where id = ? and user_id = ?", before + share,
                    g.id(), userId);
            record(g.id(), share, "ADD");
            milestone(userId, find(userId, g.id()), before, before + share);
            added.add(new Split(g.id(), g.name(), share));
            left -= share;
        }
        return new SplitResult(added, overview(userId));
    }

    private void milestone(UUID userId, Goal goal, long before, long after) {
        int step = GoalMilestone.crossed(before, after, goal.targetPaise());
        if (step > 0) {
            events.publishEvent(new GoalMilestone(userId, goal.id(), goal.name(), step, after, goal.targetPaise()));
        }
    }

    /** Newest first; the latest 100. */
    public List<Contribution> history(UUID userId, UUID id) {
        find(userId, id);
        return jdbc.query("""
                select amount_paise, kind, created_at from goal_contributions where goal_id = ?
                order by created_at desc, id limit 100
                """, (rs, n) -> new Contribution(rs.getLong(1), rs.getString(2), rs.getObject(3, OffsetDateTime.class)),
                id);
    }

    // Locked until the change is stored, so two quick "Put aside" taps are both recorded right.
    private Long savedNow(UUID userId, UUID id) {
        return jdbc.query("select saved_paise from saving_goals where id = ? and user_id = ? for update",
                rs -> rs.next() ? rs.getLong(1) : null, id, userId);
    }

    private void record(UUID goalId, long amountPaise, String kind) {
        if (amountPaise != 0) {
            jdbc.update("insert into goal_contributions (goal_id, amount_paise, kind) values (?, ?, ?)",
                    goalId, amountPaise, kind);
        }
    }

    // One goal as overview() shows it: judged together with the person's other goals.
    private GoalView assessedOne(UUID userId, UUID id) {
        find(userId, id);
        return overview(userId).goals().stream().filter(g -> g.id().equals(id)).findFirst()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND));
    }

    public void delete(UUID userId, UUID id) {
        if (jdbc.update("delete from saving_goals where id = ? and user_id = ?", id, userId) == 0) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND);
        }
    }

    private Goal validate(UUID userId, UUID id, Fields f) {
        String n = f.name() == null ? "" : f.name().strip().replaceAll("\\s+", " ");
        if (n.isEmpty()) {
            throw bad(NAME_REQUIRED);
        }
        if (n.length() > MAX_NAME) {
            throw bad(NAME_LENGTH);
        }
        Long targetPaise = f.targetPaise();
        if (targetPaise == null || targetPaise < 1 || targetPaise > MAX_PAISE) {
            throw bad(TARGET_RANGE);
        }
        long saved = f.savedPaise() == null ? 0 : f.savedPaise();
        if (saved < 0 || saved > MAX_PAISE) {
            throw bad(SAVED_RANGE);
        }
        Long planned = f.plannedPaise();
        if (planned != null && (planned < 1 || planned > MAX_PAISE)) {
            throw bad(PLANNED_RANGE);
        }
        Priority priority = parse(Priority.class, f.priority(), Priority.MEDIUM, PRIORITY_VALUES);
        Horizon horizon = parse(Horizon.class, f.horizon(), null, HORIZON_VALUES);
        LocalDate targetDate = f.targetDate();
        if (targetDate == null) {
            if (planned == null) {
                throw bad(DATE_REQUIRED);
            }
            // No date: when it's reached at the planned amount (at least tomorrow).
            long cycles = Math.max(1, (Math.max(0, targetPaise - saved) + planned - 1) / planned);
            if (cycles > 12L * MAX_YEARS) {
                throw bad(PLAN_TOO_SLOW);
            }
            targetDate = endOfCycle(today(), (int) cycles, payDay(userId));
            if (!targetDate.isAfter(today())) {
                targetDate = today().plusDays(1);
            }
        }
        // A new goal needs a future date; an old one may keep a date that has passed.
        if (id == null && !targetDate.isAfter(today())) {
            throw bad(DATE_FUTURE);
        }
        if (targetDate.isAfter(today().plusYears(MAX_YEARS))) {
            throw bad(DATE_TOO_FAR);
        }
        return new Goal(id, n, targetPaise, saved, targetDate, priority, horizon, planned);
    }

    private static <E extends Enum<E>> E parse(Class<E> type, String value, E fallback, String message) {
        if (value == null || value.isBlank()) {
            return fallback;
        }
        try {
            return Enum.valueOf(type, value.strip().toUpperCase(Locale.ROOT));
        } catch (IllegalArgumentException e) {
            throw bad(message);
        }
    }

    // ---- the coach ----

    /** Two or three lines on how to reach the goals, from Fifty30's numbers; worded by the AI when it's on. */
    public Coach coach(UUID userId) {
        CycleView current = cycleService.getCurrent(userId);
        int payDay = payDay(userId);
        List<GoalView> goals = assess(goals(userId).stream().map(g -> view(g, today(), payDay)).toList(),
                current.incomePaise(), current.savingsPaise(), current.wantsPaise(), today(), payDay).stream()
                .filter(GoalView::open)
                .sorted(FIRST)
                .toList();
        if (goals.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, NO_GOALS);
        }
        OptionalLong average = averageSaved(userId, current);
        List<CategorySpend> wants = lastCycleWants(userId, current);
        Budget budget = new Budget(current.incomePaise(), current.savingsPaise(), current.wantsPaise());
        List<String> facts = facts(goals, budget, average, wants);
        List<String> plain = plainLines(goals, budget, average, wants);
        if (ai.isEnabled() && allowAi(userId)) {
            String system = """
                    You coach a person towards their saving goals in an Indian budgeting app.
                    Write exactly 3 short lines, each under 110 characters, one per line, nothing else.
                    Use only the facts given. Copy every amount and date exactly as written; never
                    calculate, round or invent a number or a date. Be honest and realistic: if a goal
                    is out of reach on this income, say so plainly and suggest its realistic date, a
                    later deadline or a smaller target; if goals compete, say which to do first. Be
                    warm and specific. No greetings, no emojis, no bullet points.""";
            Optional<List<String>> written = ai.complete(system, String.join("\n", facts), 300)
                    .flatMap(answer -> CycleSummaryService.checked(answer, facts));
            if (written.isPresent()) {
                return new Coach(written.get(), true);
            }
        }
        return new Coach(plain, false);
    }

    /** This cycle's income, savings plan and wants plan. */
    record Budget(long incomePaise, long savingsPaise, long wantsPaise) {
    }

    static List<String> facts(List<GoalView> goals, Budget b, OptionalLong average, List<CategorySpend> wants) {
        List<String> facts = new ArrayList<>();
        facts.add("Income this pay cycle: %s. Savings plan: %s. Wants plan: %s.".formatted(
                rupees(b.incomePaise()), rupees(b.savingsPaise()), rupees(b.wantsPaise())));
        long needed = 0;
        for (GoalView g : goals) {
            needed += g.perCyclePaise();
            String onTime = g.status() == Status.PAST_DUE
                    ? "Its date %s has passed with %s still to go".formatted(g.targetDate().format(DAY),
                            rupees(g.remainingPaise()))
                    : "To make %s it needs %s each pay cycle for %d %s, %d%% of income".formatted(
                            g.targetDate().format(DAY), rupees(g.perCyclePaise()), g.cyclesLeft(),
                            g.cyclesLeft() == 1 ? "cycle" : "cycles", g.incomePercent());
            String verdict = switch (g.fit()) {
                case FITS -> "that fits in the savings plan";
                case STRETCH -> "that is a stretch: %s of it would have to come out of wants each cycle".formatted(
                        rupees(g.perCyclePaise() - g.fromSavingsPaise()));
                case OUT_OF_REACH -> g.perCyclePaise() <= b.savingsPaise() + b.wantsPaise() / 2
                        ? "that is out of reach together with the goals due before it, which use the savings plan first"
                        : "that is out of reach on this income";
                case null -> "";
            };
            facts.add("Goal \"%s\": %s target, %s saved, %s to go. %s: %s.%s".formatted(g.name(),
                    rupees(g.targetPaise()), rupees(g.savedPaise()), rupees(g.remainingPaise()), onTime, verdict,
                    g.fit() == Fit.FITS ? "" : " " + realistic(g)));
        }
        if (goals.size() > 1) {
            facts.add("All goals together need %s each pay cycle, %d%% of income.".formatted(rupees(needed),
                    b.incomePaise() > 0 ? Math.round(needed * 100.0 / b.incomePaise()) : 0));
        }
        if (average.isPresent()) {
            facts.add("Actually saved on average in recent finished pay cycles: %s.".formatted(rupees(average.getAsLong())));
        }
        if (!wants.isEmpty()) {
            facts.add("Biggest wants last pay cycle: " + String.join(", ", wants.stream()
                    .map(c -> c.name() + " " + rupees(c.spentPaise())).toList()) + ".");
        }
        return List.copyOf(facts);
    }

    // "Putting the savings plan into goals by priority and date, it's reached by 31 Aug 2027 (8 cycles)."
    private static String realistic(GoalView g) {
        if (g.realisticDate() == null) {
            return "At the savings plan it would take more than 50 years.";
        }
        int cycles = g.realisticCycles();
        String span = cycles >= 24 ? "about %d years".formatted(Math.round(cycles / 12.0))
                : "%d %s".formatted(cycles, cycles == 1 ? "cycle" : "cycles");
        return "Putting the savings plan into goals by priority and date, it's reached by %s (%s).".formatted(
                g.realisticDate().format(DAY), span);
    }

    static List<String> plainLines(List<GoalView> goals, Budget b, OptionalLong average, List<CategorySpend> wants) {
        long needed = goals.stream().mapToLong(GoalView::perCyclePaise).sum();
        GoalView worst = goals.stream().filter(g -> g.fit() == Fit.OUT_OF_REACH).findFirst()
                .or(() -> goals.stream().filter(g -> g.fit() == Fit.STRETCH).findFirst())
                .orElse(null);
        List<String> lines = new ArrayList<>();
        if (worst == null) {
            lines.add(goals.size() == 1
                    ? "Put aside %s each pay cycle to reach %s by %s: it fits in your %s savings plan.".formatted(
                            rupees(goals.getFirst().perCyclePaise()), goals.getFirst().name(),
                            goals.getFirst().targetDate().format(DAY), rupees(b.savingsPaise()))
                    : "Your goals fit in your %s savings plan: %s a pay cycle together.".formatted(
                            rupees(b.savingsPaise()), rupees(needed)));
            if (average.isPresent() && needed > average.getAsLong()) {
                lines.add("That's more than the %s you've actually saved lately, so keep wants in check.".formatted(
                        rupees(average.getAsLong())));
            }
            return List.copyOf(lines);
        }
        boolean crowded = worst.perCyclePaise() <= b.savingsPaise() + b.wantsPaise() / 2;
        if (worst.fit() == Fit.OUT_OF_REACH && crowded && worst.status() != Status.PAST_DUE) {
            lines.add("%s needs %s a pay cycle, but goals with higher priority or sooner dates use most of your %s savings plan.".formatted(
                    worst.name(), rupees(worst.perCyclePaise()), rupees(b.savingsPaise())));
        } else if (worst.fit() == Fit.OUT_OF_REACH) {
            lines.add(worst.status() == Status.PAST_DUE
                    ? "%s's date has passed with %s to go.".formatted(worst.name(), rupees(worst.remainingPaise()))
                    : "%s needs %s a pay cycle by %s, %d%% of your %s income: that isn't realistic.".formatted(
                            worst.name(), rupees(worst.perCyclePaise()), worst.targetDate().format(DAY),
                            worst.incomePercent(), rupees(b.incomePaise())));
        } else {
            lines.add("%s needs %s a pay cycle, more than your savings plan has for it: %s would come out of wants."
                    .formatted(worst.name(), rupees(worst.perCyclePaise()),
                            rupees(worst.perCyclePaise() - worst.fromSavingsPaise())));
        }
        if (worst.realisticDate() == null) {
            lines.add("At your %s savings plan it would take more than 50 years: pick a smaller target.".formatted(
                    rupees(b.savingsPaise())));
        } else if (worst.realisticCycles() >= 24) {
            lines.add("At your %s savings plan it's about %d years away (%s): treat it as a long-term goal, or start with a smaller target."
                    .formatted(rupees(b.savingsPaise()), Math.round(worst.realisticCycles() / 12.0),
                            worst.realisticDate().format(DAY)));
        } else {
            lines.add("Extend the deadline to %s: at your %s savings plan, with higher-priority and sooner goals first, it adds up to %s by then."
                    .formatted(worst.realisticDate().format(DAY), rupees(b.savingsPaise()), rupees(worst.targetPaise())));
        }
        if (worst.fit() == Fit.STRETCH && !wants.isEmpty()) {
            CategorySpend top = wants.getFirst();
            long gap = worst.perCyclePaise() - worst.fromSavingsPaise();
            lines.add("Or spend %s less on %s (%s last cycle) to keep the date.".formatted(
                    rupees(Math.min(gap, top.spentPaise())), top.name(), rupees(top.spentPaise())));
        } else if (goals.size() > 1 && goals.getFirst() != worst && !crowded) {
            lines.add("Goals with higher priority or sooner dates come first; %s gets what's left after them.".formatted(worst.name()));
        }
        return List.copyOf(lines);
    }

    // ---- helpers ----

    private List<Goal> goals(UUID userId) {
        return jdbc.query("""
                select id, name, target_paise, saved_paise, target_date, priority, horizon, planned_paise,
                       dropped_at, completed_at
                from saving_goals where user_id = ? order by target_date, created_at
                """, GoalService::goal, userId);
    }

    private Goal find(UUID userId, UUID id) {
        return jdbc.query("""
                select id, name, target_paise, saved_paise, target_date, priority, horizon, planned_paise,
                       dropped_at, completed_at
                from saving_goals where id = ? and user_id = ?
                """, GoalService::goal, id, userId).stream().findFirst()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND));
    }

    private static Goal goal(ResultSet rs, int row) throws SQLException {
        String horizon = rs.getString("horizon");
        long planned = rs.getLong("planned_paise");
        Long plannedPaise = rs.wasNull() ? null : planned;
        return new Goal(rs.getObject("id", UUID.class), rs.getString("name"), rs.getLong("target_paise"),
                rs.getLong("saved_paise"), rs.getObject("target_date", LocalDate.class),
                Priority.valueOf(rs.getString("priority")), horizon == null ? null : Horizon.valueOf(horizon),
                plannedPaise, rs.getObject("dropped_at", OffsetDateTime.class),
                rs.getObject("completed_at", OffsetDateTime.class));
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
