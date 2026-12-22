package com.financetracker.demo;

import java.time.Clock;
import java.time.LocalDate;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.category.Category;
import com.financetracker.category.CategoryRepository;
import com.financetracker.common.BudgetType;
import com.financetracker.cycle.Cycle;
import com.financetracker.cycle.CycleService;
import com.financetracker.expense.Expense;
import com.financetracker.expense.ExpenseRepository;
import com.financetracker.user.User;
import com.financetracker.user.UserRepository;

/**
 * Starts a demo visit. The demo account can't be changed by its visitors, so without help its
 * new pay cycles would stay empty: the first visit of a cycle with no expenses fills it with the
 * sample below, dated from the cycle's first day up to today.
 */
@Service
public class DemoService {

    public static final String NOT_AVAILABLE = "The demo is not available right now";

    record Sample(int day, long rupees, String description, String category) {
    }

    // Day 0 is pay day. Category names are the default categories every account starts with.
    static final List<Sample> SAMPLES = List.of(
            new Sample(0, 22_000, "House rent", "Rent"),
            new Sample(1, 5_000, "Index fund SIP", "Investments"),
            new Sample(4, 199, "Netflix", "Subscriptions"),
            new Sample(5, 3_400, "BigBasket weekly order", "Groceries"),
            new Sample(7, 1_200, "Electricity bill", "Utilities and Bills"),
            new Sample(9, 600, "Metro card recharge", "Transport"),
            new Sample(11, 640, "Swiggy dinner", "Dining"),
            new Sample(12, 900, "Movie with friends", "Entertainment"),
            new Sample(13, 1_850, "Vegetables and fruit", "Groceries"),
            new Sample(15, 1_499, "Running shoes", "Shopping"),
            new Sample(17, 350, "Uber to office", "Transport"),
            new Sample(18, 650, "Pharmacy", "Health"),
            new Sample(19, 420, "Coffee and snacks", "Dining"),
            new Sample(21, 2_600, "BigBasket weekly order", "Groceries"),
            new Sample(24, 800, "Dinner out", "Dining"),
            new Sample(26, 1_100, "Mobile and internet", "Utilities and Bills"));

    private final DemoAccount demo;
    private final UserRepository users;
    private final CycleService cycles;
    private final CategoryRepository categories;
    private final ExpenseRepository expenses;
    private final Clock clock;

    public DemoService(DemoAccount demo, UserRepository users, CycleService cycles, CategoryRepository categories,
            ExpenseRepository expenses, Clock clock) {
        this.demo = demo;
        this.users = users;
        this.cycles = cycles;
        this.categories = categories;
        this.expenses = expenses;
        this.clock = clock;
    }

    /** The demo account's id, after making sure its current cycle has something to show. */
    @Transactional
    public UUID start() {
        UUID userId = demo.userId()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_AVAILABLE));
        User user = users.findByIdForUpdate(userId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_AVAILABLE));
        if (user.getPayDay() == null || user.getDeletionScheduledAt() != null) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_AVAILABLE);
        }
        // Under the user lock, so two visitors at once fill the cycle only once.
        Cycle cycle = cycles.currentCycleForLockedUser(user);
        if (!expenses.existsByUserIdAndExpenseDateBetween(userId, cycle.getPeriodStart(), cycle.getPeriodEnd())) {
            fill(userId, cycle);
        }
        return userId;
    }

    private void fill(UUID userId, Cycle cycle) {
        LocalDate today = LocalDate.now(clock);
        Map<String, Category> byName = new HashMap<>();
        for (Category category : categories.findAllByUserId(userId)) {
            if (!category.isArchived()) {
                byName.put(category.getName(), category);
            }
        }
        for (Sample sample : SAMPLES) {
            LocalDate date = cycle.getPeriodStart().plusDays(sample.day());
            Category category = byName.get(sample.category());
            if (date.isAfter(today) || date.isAfter(cycle.getPeriodEnd()) || category == null
                    || category.getType() == null) {
                continue;
            }
            BudgetType type = category.getType();
            // Straight to the repository: no budget alerts for sample data.
            expenses.save(new Expense(userId, category.getId(), type, sample.rupees() * 100, date,
                    sample.description()));
        }
    }
}
