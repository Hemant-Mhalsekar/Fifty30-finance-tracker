package com.financetracker.expense;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.category.Category;
import com.financetracker.category.CategoryRepository;
import com.financetracker.common.BudgetType;
import com.financetracker.smartadd.MerchantCategories;

/**
 * Bank or UPI statements as CSV. The file is read on the phone or in the browser; only the rows
 * the person picked come here. Preview guesses a category for each (their own history first, then
 * known merchants) and marks rows already logged; import saves the rest together, all or nothing.
 */
@Service
public class ExpenseImportService {

    public static final int MAX_ROWS = 1000;
    public static final String NO_ROWS = "Add at least one row";
    public static final String TOO_MANY = "At most 1000 rows at a time";

    /** One statement line: money out on a day. */
    public record Line(LocalDate date, String description, long amountPaise) {
    }

    /** A line with the guessed category (null when none could be guessed) and whether it's already logged. */
    public record Guess(LocalDate date, String description, long amountPaise, UUID categoryId, BudgetType type,
            boolean duplicate) {
    }

    /** A line to save, with the category the person settled on. */
    public record Row(LocalDate date, String description, long amountPaise, UUID categoryId, BudgetType type,
            PaymentMethod paymentMethod) {
    }

    public record Result(int added, int skipped) {
    }

    private final ExpenseRepository expenses;
    private final CategoryRepository categories;
    private final ExpenseService expenseService;

    public ExpenseImportService(ExpenseRepository expenses, CategoryRepository categories,
            ExpenseService expenseService) {
        this.expenses = expenses;
        this.categories = categories;
        this.expenseService = expenseService;
    }

    @Transactional(readOnly = true)
    public List<Guess> preview(UUID userId, List<Line> lines) {
        checkSize(lines);
        // Categories with a type; "Other" needs the person to pick the type, so it is never guessed.
        Map<String, Category> byName = new LinkedHashMap<>();
        Map<UUID, Category> byId = new HashMap<>();
        for (Category c : categories.findAllByUserId(userId)) {
            if (!c.isArchived() && c.getType() != null) {
                byName.put(c.getName().toLowerCase(Locale.ROOT), c);
                byId.put(c.getId(), c);
            }
        }
        Set<String> logged = loggedKeys(userId, lines);
        Set<String> seen = new HashSet<>();
        Map<String, Optional<Category>> remembered = new HashMap<>();
        List<Guess> out = new ArrayList<>();
        for (Line line : lines) {
            String description = clean(line.description());
            String key = key(line.date(), line.amountPaise(), description);
            // Already logged, or the same line twice in this file.
            boolean duplicate = logged.contains(key) || !seen.add(key);
            Category category = remembered.computeIfAbsent(description.toLowerCase(Locale.ROOT),
                    d -> expenses
                            .findFirstByUserIdAndDescriptionIgnoreCaseOrderByExpenseDateDescCreatedAtDesc(userId,
                                    description)
                            .map(e -> byId.get(e.getCategoryId()))
                            .or(() -> MerchantCategories.guess(description)
                                    .map(name -> byName.get(name.toLowerCase(Locale.ROOT)))))
                    .orElse(null);
            out.add(new Guess(line.date(), description, line.amountPaise(),
                    category == null ? null : category.getId(), category == null ? null : category.getType(),
                    duplicate));
        }
        return out;
    }

    /**
     * Saves every row that isn't already logged before this import, checked like a single expense. One bad row stops
     * the whole import, so a file never goes in half.
     */
    @Transactional
    public Result importRows(UUID userId, List<Row> rows) {
        checkSize(rows);
        List<Line> lines = rows.stream().map(r -> new Line(r.date(), r.description(), r.amountPaise())).toList();
        Set<String> logged = loggedKeys(userId, lines);
        int added = 0;
        int skipped = 0;
        for (Row row : rows) {
            String description = clean(row.description());
            // Skipped only when it's already in Fifty30. Two identical rows in one file (two ₹20 teas
            // on the same day) are both imported when the person ticked both.
            if (logged.contains(key(row.date(), row.amountPaise(), description))) {
                skipped++;
                continue;
            }
            expenseService.createImported(userId, row.amountPaise(), row.categoryId(), description, row.date(),
                    row.type());
            added++;
        }
        return new Result(added, skipped);
    }

    private static void checkSize(List<?> rows) {
        if (rows == null || rows.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, NO_ROWS);
        }
        if (rows.size() > MAX_ROWS) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, TOO_MANY);
        }
    }

    // Day, amount and description of everything logged between the file's first and last dates.
    private Set<String> loggedKeys(UUID userId, List<Line> lines) {
        LocalDate from = null;
        LocalDate to = null;
        for (Line l : lines) {
            if (l.date() == null) {
                continue;
            }
            from = from == null || l.date().isBefore(from) ? l.date() : from;
            to = to == null || l.date().isAfter(to) ? l.date() : to;
        }
        Set<String> keys = new HashSet<>();
        if (from == null) {
            return keys;
        }
        for (Expense e : expenses.findByUserIdAndExpenseDateBetween(userId, from, to)) {
            keys.add(key(e.getExpenseDate(), e.getAmountPaise(), e.getDescription()));
        }
        return keys;
    }

    private static String key(LocalDate date, long amountPaise, String description) {
        return date + "|" + amountPaise + "|" + (description == null ? "" : description.trim().toLowerCase(Locale.ROOT));
    }

    // Statement text can be long and spaced oddly; the expense keeps at most 200 characters.
    private static String clean(String description) {
        String d = description == null ? "" : description.strip().replaceAll("\\s+", " ");
        return d.length() > 200 ? d.substring(0, 200).strip() : d;
    }
}
