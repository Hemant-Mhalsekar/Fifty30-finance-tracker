package com.financetracker.recurring;

import java.time.Clock;
import java.time.LocalDate;
import java.time.YearMonth;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.financetracker.category.Category;
import com.financetracker.category.CategoryRepository;
import com.financetracker.common.BudgetType;
import com.financetracker.expense.Expense;
import com.financetracker.expense.ExpenseRepository;

/**
 * Spots payments that look monthly (rent, Netflix, the gym) in the expenses of the last four
 * months and suggests making them recurring payments. Same description (any case) in at least 3
 * different months, about once a month, at about the same amount and day of the month. Payments
 * that already are recurring, and ones the person said aren't, are left out. No AI.
 */
@Service
public class RecurringSuggestionService {

    /** A payment that looks monthly: the latest amount, category and type, and the usual day. */
    public record Suggestion(String description, long amountPaise, UUID categoryId, BudgetType type,
            int dayOfMonth, int timesSeen, LocalDate lastDate) {
    }

    static final int WINDOW_DAYS = 120;
    static final int MIN_MONTHS = 3;
    // Amounts within 25% of the usual one (bills vary a little), days within a week.
    static final double AMOUNT_SPREAD = 0.25;
    static final int DAY_SPREAD = 7;
    static final int MAX_SUGGESTIONS = 5;
    public static final int MAX_DESCRIPTION = 200;

    private final ExpenseRepository expenses;
    private final RecurringExpenseRepository recurring;
    private final CategoryRepository categories;
    private final JdbcTemplate jdbc;
    private final Clock clock;

    public RecurringSuggestionService(ExpenseRepository expenses, RecurringExpenseRepository recurring,
            CategoryRepository categories, JdbcTemplate jdbc, Clock clock) {
        this.expenses = expenses;
        this.recurring = recurring;
        this.categories = categories;
        this.jdbc = jdbc;
        this.clock = clock;
    }

    @Transactional(readOnly = true)
    public List<Suggestion> suggestions(UUID userId) {
        LocalDate today = LocalDate.now(clock);
        List<Expense> recent = expenses.searchAll(userId, today.minusDays(WINDOW_DAYS - 1), today, null, null, null);

        Set<String> skip = new HashSet<>(jdbc.queryForList(
                "select description_key from recurring_suggestion_dismissals where user_id = ?", String.class, userId));
        for (RecurringExpense r : recurring.findAllByUserId(userId)) {
            skip.add(key(r.getDescription()));
        }
        Set<UUID> usable = categories.findAllByUserId(userId).stream()
                .filter(c -> !c.isArchived())
                .map(Category::getId)
                .collect(Collectors.toSet());

        Map<String, List<Expense>> byKey = new LinkedHashMap<>();
        for (Expense e : recent) {
            String k = key(e.getDescription());
            if (!k.isEmpty() && !skip.contains(k)) {
                byKey.computeIfAbsent(k, x -> new ArrayList<>()).add(e);
            }
        }

        List<Suggestion> found = new ArrayList<>();
        for (List<Expense> group : byKey.values()) {
            suggest(group).filter(s -> usable.contains(s.categoryId())).ifPresent(found::add);
        }
        found.sort(Comparator.comparingLong(Suggestion::amountPaise).reversed()
                .thenComparing(Suggestion::description));
        return found.size() > MAX_SUGGESTIONS ? List.copyOf(found.subList(0, MAX_SUGGESTIONS)) : List.copyOf(found);
    }

    /** The group of expenses with one description (oldest first) as a suggestion, if it looks monthly. */
    static java.util.Optional<Suggestion> suggest(List<Expense> group) {
        Set<YearMonth> months = new HashSet<>();
        for (Expense e : group) {
            months.add(YearMonth.from(e.getExpenseDate()));
        }
        // About once a month: chai every day is not a recurring payment.
        if (months.size() < MIN_MONTHS || group.size() > months.size() + 1) {
            return java.util.Optional.empty();
        }
        long usual = median(group.stream().map(Expense::getAmountPaise).sorted().toList());
        for (Expense e : group) {
            if (Math.abs(e.getAmountPaise() - usual) > usual * AMOUNT_SPREAD) {
                return java.util.Optional.empty();
            }
        }
        List<Integer> days = group.stream().map(e -> e.getExpenseDate().getDayOfMonth()).sorted().toList();
        if (days.getLast() - days.getFirst() > DAY_SPREAD) {
            return java.util.Optional.empty();
        }
        Expense latest = group.stream()
                .max(Comparator.comparing(Expense::getExpenseDate).thenComparing(Expense::getCreatedAt))
                .orElseThrow();
        return java.util.Optional.of(new Suggestion(latest.getDescription().strip(), latest.getAmountPaise(),
                latest.getCategoryId(), latest.getCategoryType(), days.get(days.size() / 2), group.size(),
                latest.getExpenseDate()));
    }

    /** "Not a recurring payment": stop suggesting this description. */
    @Transactional
    public void dismiss(UUID userId, String description) {
        String k = key(description);
        if (k.isEmpty()) {
            return;
        }
        jdbc.update("""
                insert into recurring_suggestion_dismissals (user_id, description_key) values (?, ?)
                on conflict (user_id, description_key) do nothing
                """, userId, k);
    }

    static String key(String description) {
        String k = description == null ? "" : description.strip().replaceAll("\\s+", " ").toLowerCase(Locale.ROOT);
        return k.length() > MAX_DESCRIPTION ? k.substring(0, MAX_DESCRIPTION) : k;
    }

    private static long median(List<Long> sorted) {
        int n = sorted.size();
        return n % 2 == 1 ? sorted.get(n / 2) : (sorted.get(n / 2 - 1) + sorted.get(n / 2)) / 2;
    }
}
