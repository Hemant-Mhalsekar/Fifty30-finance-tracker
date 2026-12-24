package com.financetracker.demo;

import java.time.Clock;
import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.Month;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.category.Category;
import com.financetracker.category.CategoryRepository;
import com.financetracker.common.BudgetType;
import com.financetracker.cycle.Cycle;
import com.financetracker.cycle.CycleCalculator;
import com.financetracker.cycle.CyclePeriod;
import com.financetracker.cycle.CycleRepository;
import com.financetracker.cycle.CycleService;
import com.financetracker.expense.Expense;
import com.financetracker.expense.ExpenseRepository;
import com.financetracker.recurring.RecurringExpense;
import com.financetracker.recurring.RecurringExpenseRepository;
import com.financetracker.recurring.Schedule;
import com.financetracker.user.User;
import com.financetracker.user.UserRepository;

/**
 * Starts a demo visit. The demo account can't be changed by its visitors, so it fills itself: the
 * first visit makes sure there is a year of history (the 11 pay cycles before this one, each with a
 * realistic month of expenses, a Diwali bonus and seasonal spending), saving goals and recurring
 * payments, and every visit makes sure the current cycle has expenses up to today. Each part is only
 * added when it is missing, so nothing is added twice.
 */
@Service
public class DemoService {

    public static final String NOT_AVAILABLE = "The demo is not available right now";

    /** How many pay cycles of history before the current one. */
    static final int HISTORY_CYCLES = 11;

    private final DemoAccount demo;
    private final UserRepository users;
    private final CycleService cycles;
    private final CycleRepository cycleRepository;
    private final CategoryRepository categories;
    private final ExpenseRepository expenses;
    private final RecurringExpenseRepository recurring;
    private final JdbcTemplate jdbc;
    private final Clock clock;

    public DemoService(DemoAccount demo, UserRepository users, CycleService cycles, CycleRepository cycleRepository,
            CategoryRepository categories, ExpenseRepository expenses, RecurringExpenseRepository recurring,
            JdbcTemplate jdbc, Clock clock) {
        this.demo = demo;
        this.users = users;
        this.cycles = cycles;
        this.cycleRepository = cycleRepository;
        this.categories = categories;
        this.expenses = expenses;
        this.recurring = recurring;
        this.jdbc = jdbc;
        this.clock = clock;
    }

    /** The demo account's id, after making sure it has something to show. */
    @Transactional
    public UUID start() {
        UUID userId = demo.userId()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_AVAILABLE));
        User user = users.findByIdForUpdate(userId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_AVAILABLE));
        if (user.getPayDay() == null || user.getDeletionScheduledAt() != null) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_AVAILABLE);
        }
        // Under the user lock, so two visitors at once fill everything only once.
        Cycle current = cycles.currentCycleForLockedUser(user);
        Map<String, Category> byName = categoriesByName(userId);
        addHistory(user, current, byName);
        if (!hasExpenses(userId, current)) {
            fill(userId, current, byName);
        }
        if (countGoals(userId) == 0) {
            addGoals(userId, current);
        }
        if (recurring.countByUserId(userId) == 0) {
            addRecurring(userId, current, byName);
        }
        return userId;
    }

    // ---- a year of pay cycles ----

    private void addHistory(User user, Cycle current, Map<String, Category> byName) {
        UUID userId = user.getId();
        LocalDate from = current.getPeriodStart().minusMonths(HISTORY_CYCLES);
        List<Cycle> stored = cycleRepository.findAllByUserIdOrderByPeriodStartDesc(userId);
        Cycle earliest = stored.getLast();

        // The cycles before the earliest stored one, back to a year ago, with the same salary and split.
        LocalDate end = earliest.getPeriodStart().minusDays(1);
        List<Cycle> all = new ArrayList<>(stored);
        while (!end.isBefore(from)) {
            CyclePeriod period = CycleCalculator.containing(end, user.getPayDay());
            Cycle cycle = new Cycle(userId, period.start(), end, earliest.getSalaryPaise(), earliest.getNeedsPct(),
                    earliest.getWantsPct(), earliest.getSavingsPct(), earliest.getNeedsPaise(),
                    earliest.getWantsPaise(), earliest.getSavingsPaise());
            // Without the earliest cycle's own bonus; Diwali's cycle gets one of its own.
            long bonus = monthOf(cycle) == Month.NOVEMBER ? earliest.getSalaryPaise() / 2 : 0;
            cycle.rebudget(earliest.getSalaryPaise(), bonus, earliest.getNeedsPct(), earliest.getWantsPct(),
                    earliest.getSavingsPct());
            all.add(cycleRepository.save(cycle));
            end = period.start().minusDays(1);
        }

        for (Cycle cycle : all) {
            if (cycle.getPeriodEnd().isBefore(current.getPeriodStart()) && !cycle.getPeriodEnd().isBefore(from)
                    && !hasExpenses(userId, cycle)) {
                fill(userId, cycle, byName);
            }
        }
    }

    private boolean hasExpenses(UUID userId, Cycle cycle) {
        return expenses.existsByUserIdAndExpenseDateBetween(userId, cycle.getPeriodStart(), cycle.getPeriodEnd());
    }

    /** The month most of the cycle falls in, like the reports name it. */
    private static Month monthOf(Cycle cycle) {
        long days = ChronoUnit.DAYS.between(cycle.getPeriodStart(), cycle.getPeriodEnd());
        return cycle.getPeriodStart().plusDays(days / 2).getMonth();
    }

    // ---- a month of expenses ----

    record Planned(int day, long rupees, String description, String category) {
    }

    /**
     * A realistic month for the cycle: the fixed bills, weekly groceries, weekend dining, some
     * shopping and fun, and what that month brings (Holi, summer bills, Diwali, a year-end trip).
     * The same cycle always gets the same month, so the demo looks the same to everyone.
     */
    static List<Planned> month(LocalDate start, LocalDate end, Month month) {
        Random rnd = new Random(start.toEpochDay());
        int days = (int) ChronoUnit.DAYS.between(start, end) + 1;
        List<Planned> plan = new ArrayList<>();
        plan.add(new Planned(0, 22_000, "House rent", "Rent"));
        plan.add(new Planned(1, 5_000, "Index fund SIP", "Investments"));
        plan.add(new Planned(4, 199, "Netflix", "Subscriptions"));
        plan.add(new Planned(6, 129, "Spotify", "Subscriptions"));
        boolean summer = month == Month.APRIL || month == Month.MAY || month == Month.JUNE;
        plan.add(new Planned(7, vary(rnd, summer ? 2_300 : 1_200, 0.2), "Electricity bill", "Utilities and Bills"));
        plan.add(new Planned(26, 599, "Mobile and internet", "Utilities and Bills"));
        String[] groceries = {"BigBasket weekly order", "Vegetables and fruit", "Blinkit groceries", "Monthly staples"};
        for (int i = 0; i < 4; i++) {
            plan.add(new Planned(2 + i * 7, vary(rnd, 2_400, 0.35), groceries[i], "Groceries"));
        }
        String[] rides = {"Metro card recharge", "Uber to office", "Auto rickshaw", "Petrol"};
        for (int i = 0; i < 4; i++) {
            plan.add(new Planned(3 + i * 7, vary(rnd, 450, 0.5), rides[i], "Transport"));
        }
        // Dining mostly at weekends, more at the end of the year.
        String[] dining = {"Swiggy dinner", "Zomato order", "Dinner out", "Cafe with friends", "Coffee and snacks"};
        double eatOut = month == Month.DECEMBER || month == Month.OCTOBER ? 0.8 : 0.55;
        for (int d = 0; d < days; d++) {
            DayOfWeek weekday = start.plusDays(d).getDayOfWeek();
            boolean weekend = weekday == DayOfWeek.SATURDAY || weekday == DayOfWeek.SUNDAY;
            if (rnd.nextDouble() < (weekend ? eatOut : 0.12)) {
                plan.add(new Planned(d, vary(rnd, weekend ? 750 : 320, 0.45), dining[rnd.nextInt(dining.length)],
                        "Dining"));
            }
        }
        plan.add(new Planned(10 + rnd.nextInt(5), vary(rnd, 900, 0.4), "Movie with friends", "Entertainment"));
        String[] shopping = {"Clothes", "Amazon order", "Home decor", "Running shoes", "Books"};
        plan.add(new Planned(15 + rnd.nextInt(6), vary(rnd, 1_600, 0.6), shopping[rnd.nextInt(shopping.length)],
                "Shopping"));
        if (rnd.nextDouble() < 0.4) {
            plan.add(new Planned(rnd.nextInt(days), vary(rnd, 650, 0.5), "Pharmacy", "Health"));
        }
        switch (month) {
            case JANUARY -> {
                plan.add(new Planned(0, 2_400, "New Year party", "Dining"));
                plan.add(new Planned(5, 1_500, "Gym membership", "Health"));
            }
            case MARCH -> plan.add(new Planned(12, 1_200, "Holi colours and sweets", "Shopping"));
            case MAY -> plan.add(new Planned(9, 1_800, "AC service", "Utilities and Bills"));
            case JUNE -> plan.add(new Planned(14, 2_999, "Online course", "Courses and Learning"));
            case AUGUST -> plan.add(new Planned(18, 2_000, "Raksha Bandhan gift", "Shopping"));
            case SEPTEMBER -> plan.add(new Planned(20, 3_500, "Weekend trip to Lonavala", "Entertainment"));
            case OCTOBER -> plan.add(new Planned(22, 2_500, "Navratri outfits", "Shopping"));
            case NOVEMBER -> {
                plan.add(new Planned(5, 7_500, "Diwali shopping", "Shopping"));
                plan.add(new Planned(6, 3_200, "Sweets and gifts", "Shopping"));
                plan.add(new Planned(8, 10_000, "Bonus into index fund", "Investments"));
            }
            case DECEMBER -> {
                plan.add(new Planned(12, 8_400, "Goa trip flights", "Entertainment"));
                plan.add(new Planned(20, 4_200, "Goa stay", "Entertainment"));
            }
            default -> {
            }
        }
        return plan;
    }

    /** Within spread of base, to the nearest ₹10. */
    private static long vary(Random rnd, long base, double spread) {
        return Math.max(10, Math.round(base * (1 + spread * (rnd.nextDouble() * 2 - 1)) / 10.0) * 10);
    }

    private void fill(UUID userId, Cycle cycle, Map<String, Category> byName) {
        LocalDate today = LocalDate.now(clock);
        for (Planned planned : month(cycle.getPeriodStart(), cycle.getPeriodEnd(), monthOf(cycle))) {
            LocalDate date = cycle.getPeriodStart().plusDays(planned.day());
            Category category = byName.get(planned.category());
            if (date.isAfter(today) || date.isAfter(cycle.getPeriodEnd()) || category == null
                    || category.getType() == null) {
                continue;
            }
            // Straight to the repository: no budget alerts for sample data.
            expenses.save(new Expense(userId, category.getId(), category.getType(), planned.rupees() * 100, date,
                    planned.description()));
        }
    }

    private Map<String, Category> categoriesByName(UUID userId) {
        Map<String, Category> byName = new HashMap<>();
        for (Category category : categories.findAllByUserId(userId)) {
            if (!category.isArchived()) {
                byName.put(category.getName(), category);
            }
        }
        return byName;
    }

    // ---- goals and recurring payments ----

    private int countGoals(UUID userId) {
        Integer count = jdbc.queryForObject("select count(*) from saving_goals where user_id = ?", Integer.class,
                userId);
        return count == null ? 0 : count;
    }

    /** Three goals that tell different stories: on track, a stretch, and a long-term one. */
    private void addGoals(UUID userId, Cycle current) {
        LocalDate today = LocalDate.now(clock);
        long income = current.getIncomePaise();
        Object[][] goals = {
                {"Emergency fund", income * 3, income, today.plusMonths(14), "HIGH", "LONG", null},
                {"Goa trip", 3_500_000L, 1_800_000L, today.plusMonths(4), "MEDIUM", null, null},
                {"New phone", 6_000_000L, 900_000L, today.plusMonths(6), "LOW", null, 600_000L},
        };
        for (Object[] g : goals) {
            UUID id = jdbc.queryForObject("""
                    insert into saving_goals (user_id, name, target_paise, saved_paise, target_date, priority, horizon,
                                              planned_paise)
                    values (?, ?, ?, ?, ?, ?, ?, ?) returning id
                    """, UUID.class, userId, g[0], g[1], g[2], g[3], g[4], g[5], g[6]);
            addGoalHistory(id, (Long) g[2], today);
        }
    }

    // What's saved, as it got there: a start four months ago, then a "Put aside" each month.
    private void addGoalHistory(UUID goalId, long saved, LocalDate today) {
        long start = saved * 2 / 5 / 100 * 100;
        long each = (saved - start) / 3 / 100 * 100;
        long[] amounts = {start, each, each, saved - start - 2 * each};
        String[] kinds = {"START", "ADD", "ADD", "ADD"};
        for (int i = 0; i < amounts.length; i++) {
            if (amounts[i] <= 0) {
                continue;
            }
            OffsetDateTime at = today.minusMonths(3 - i).withDayOfMonth(1).atTime(10, 0)
                    .atOffset(ZoneOffset.ofHoursMinutes(5, 30));
            jdbc.update("insert into goal_contributions (goal_id, amount_paise, kind, created_at) values (?, ?, ?, ?)",
                    goalId, amounts[i], kinds[i], at);
        }
    }

    private void addRecurring(UUID userId, Cycle current, Map<String, Category> byName) {
        // Due next on the next cycle's days, so none of them is waiting to be confirmed in the demo.
        LocalDate next = current.getPeriodEnd().plusDays(1);
        Object[][] items = {
                {"Rent", 2_200_000L, "House rent", 0},
                {"Investments", 500_000L, "Index fund SIP", 1},
                {"Subscriptions", 19_900L, "Netflix", 4},
                {"Subscriptions", 12_900L, "Spotify", 6},
                {"Utilities and Bills", 59_900L, "Mobile and internet", 26},
        };
        for (Object[] item : items) {
            Category category = byName.get((String) item[0]);
            if (category == null || category.getType() == null) {
                continue;
            }
            LocalDate due = next.plusDays((Integer) item[3]);
            Schedule schedule = Schedule.monthly(Math.min(due.getDayOfMonth(), 28));
            recurring.saveAndFlush(new RecurringExpense(userId, category.getId(), category.getType(), (Long) item[1],
                    (String) item[2], schedule, schedule.firstOnOrAfter(due)));
        }
    }
}
