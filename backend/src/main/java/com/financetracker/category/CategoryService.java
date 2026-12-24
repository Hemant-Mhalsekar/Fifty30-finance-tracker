package com.financetracker.category;

import java.util.Comparator;
import java.util.List;
import java.util.UUID;

import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.common.BudgetType;
import com.financetracker.expense.ExpenseRepository;
import com.financetracker.recurring.RecurringExpenseRepository;

@Service
public class CategoryService {

    private static final long MAX_CATEGORIES_PER_USER = 50;
    private static final String DUPLICATE_NAME_MESSAGE =
            "A category with this name already exists. If it is archived, restore it instead.";
    private static final String PROTECTED_CATEGORY_MESSAGE = "This category cannot be changed";
    private static final String CATEGORY_HAS_EXPENSES_MESSAGE =
            "This category has expenses. Archive it instead.";
    private static final String CATEGORY_HAS_RECURRING_MESSAGE =
            "A recurring expense uses this category. Delete or change it first, or archive the category.";

    // Sort order: NEED (0), WANT (1), INVESTMENT (2), null type last (3); then name ignoring case.
    private static final Comparator<CategoryView> CATEGORY_ORDER = Comparator
            .comparingInt((CategoryView c) -> typeRank(c.type()))
            .thenComparing(CategoryView::name, String.CASE_INSENSITIVE_ORDER);

    private final CategoryRepository categoryRepository;
    private final ExpenseRepository expenseRepository;
    private final RecurringExpenseRepository recurringExpenseRepository;

    public CategoryService(
            CategoryRepository categoryRepository,
            ExpenseRepository expenseRepository,
            RecurringExpenseRepository recurringExpenseRepository) {
        this.categoryRepository = categoryRepository;
        this.expenseRepository = expenseRepository;
        this.recurringExpenseRepository = recurringExpenseRepository;
    }

    @Transactional(readOnly = true)
    public List<CategoryView> list(UUID userId, boolean includeArchived) {
        return categoryRepository.findAllByUserId(userId).stream()
                .filter(c -> includeArchived || !c.isArchived())
                .map(CategoryView::from)
                .sorted(CATEGORY_ORDER)
                .toList();
    }

    @Transactional
    public CategoryView create(UUID userId, String name, BudgetType type) {
        return create(userId, name, type, null);
    }

    @Transactional
    public CategoryView create(UUID userId, String name, BudgetType type, String emoji) {
        return create(userId, name, type, emoji, null);
    }

    @Transactional
    public CategoryView create(UUID userId, String name, BudgetType type, String emoji, Long limitPaise) {
        String trimmedName = validateAndTrimName(name);
        String cleanEmoji = validateEmoji(emoji);
        Long limit = limitPaise == null ? null : validateLimit(limitPaise);
        if (type == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Type is required");
        }
        if (categoryRepository.countByUserId(userId) >= MAX_CATEGORIES_PER_USER) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Category limit reached");
        }
        if (categoryRepository.existsByUserIdAndNameIgnoreCase(userId, trimmedName)) {
            throw duplicateName();
        }

        Category category;
        try {
            Category created = new Category(userId, trimmedName, type);
            created.setEmoji(cleanEmoji);
            created.setLimitPaise(limit);
            category = categoryRepository.saveAndFlush(created);
        } catch (DataIntegrityViolationException e) {
            throw duplicateName();
        }
        return CategoryView.from(category);
    }

    @Transactional
    public CategoryView update(UUID userId, UUID id, String name, BudgetType type, Boolean archived) {
        return update(userId, id, name, type, archived, null);
    }

    @Transactional
    public CategoryView update(UUID userId, UUID id, String name, BudgetType type, Boolean archived, String emoji) {
        return update(userId, id, name, type, archived, emoji, null);
    }

    @Transactional
    public CategoryView update(UUID userId, UUID id, String name, BudgetType type, Boolean archived, String emoji,
            Long limitPaise) {
        if (name == null && type == null && archived == null && emoji == null && limitPaise == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Nothing to update");
        }

        Category category = categoryRepository.findByIdAndUserId(id, userId)
                .orElseThrow(CategoryService::notFound);
        // Other can't be renamed, retyped or archived, but it can get an emoji and a limit like any category.
        if (category.getType() == null && (name != null || type != null || archived != null)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, PROTECTED_CATEGORY_MESSAGE);
        }
        if (emoji != null) {
            category.setEmoji(validateEmoji(emoji));
        }
        if (limitPaise != null) {
            category.setLimitPaise(limitPaise == 0 ? null : validateLimit(limitPaise));
        }

        if (name != null) {
            String trimmedName = validateAndTrimName(name);
            if (categoryRepository.existsByUserIdAndNameIgnoreCaseAndIdNot(userId, trimmedName, id)) {
                throw duplicateName();
            }
            category.setName(trimmedName);
        }
        if (type != null) {
            category.setType(type);
        }
        if (archived != null) {
            category.setArchived(archived);
        }

        try {
            categoryRepository.flush();
        } catch (DataIntegrityViolationException e) {
            throw duplicateName();
        }
        return CategoryView.from(category);
    }

    @Transactional
    public void delete(UUID userId, UUID id) {
        Category category = categoryRepository.findByIdAndUserId(id, userId)
                .orElseThrow(CategoryService::notFound);
        if (category.getType() == null) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, PROTECTED_CATEGORY_MESSAGE);
        }
        if (expenseRepository.existsByUserIdAndCategoryId(userId, id)) {
            throw categoryHasExpenses();
        }
        if (recurringExpenseRepository.existsByUserIdAndCategoryId(userId, id)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, CATEGORY_HAS_RECURRING_MESSAGE);
        }

        try {
            categoryRepository.delete(category);
            categoryRepository.flush();
        } catch (DataIntegrityViolationException e) {
            throw categoryHasExpenses();
        }
    }

    static final String EMOJI_TOO_LONG = "Choose one emoji";

    public static final String LIMIT_RANGE = "Limit must be between ₹1 and ₹10,00,00,000";

    // A limit per pay cycle: whole paise, ₹1 up to the largest amount anywhere in Fifty30.
    private static long validateLimit(long limitPaise) {
        if (limitPaise < 100 || limitPaise > 10_000_000_000L) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, LIMIT_RANGE);
        }
        return limitPaise;
    }

    /** Blank means none; otherwise one emoji (up to 16 characters, for skin tones and joined emoji). */
    static String validateEmoji(String emoji) {
        if (emoji == null || emoji.isBlank()) {
            return null;
        }
        String trimmed = emoji.strip();
        if (trimmed.length() > 16 || trimmed.codePoints().anyMatch(Character::isLetterOrDigit)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, EMOJI_TOO_LONG);
        }
        return trimmed;
    }

    private static String validateAndTrimName(String name) {
        if (name == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Name is required");
        }
        String trimmed = name.trim();
        if (trimmed.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Name is required");
        }
        if (trimmed.length() > 50) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Name must be at most 50 characters");
        }
        return trimmed;
    }

    private static int typeRank(BudgetType type) {
        if (type == null) {
            return 3;
        }
        return switch (type) {
            case NEED -> 0;
            case WANT -> 1;
            case INVESTMENT -> 2;
        };
    }

    private static ResponseStatusException notFound() {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "Category not found");
    }

    private static ResponseStatusException duplicateName() {
        return new ResponseStatusException(HttpStatus.CONFLICT, DUPLICATE_NAME_MESSAGE);
    }

    private static ResponseStatusException categoryHasExpenses() {
        return new ResponseStatusException(HttpStatus.CONFLICT, CATEGORY_HAS_EXPENSES_MESSAGE);
    }
}
