package com.financetracker.expense;

import java.time.Clock;
import java.time.LocalDate;
import java.util.Comparator;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.TreeSet;
import java.util.UUID;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.category.Category;
import com.financetracker.category.CategoryRepository;
import com.financetracker.common.BudgetType;

@Service
public class ExpenseService {

    private static final long MAX_EXPENSES_PER_USER = 20_000;
    private static final long MIN_AMOUNT_PAISE = 1;
    private static final long MAX_AMOUNT_PAISE = 10_000_000_000L;
    private static final LocalDate MIN_EXPENSE_DATE = LocalDate.of(2000, 1, 1);
    private static final Sort EXPENSE_SORT = Sort.by(
            Sort.Order.desc("expenseDate"),
            Sort.Order.desc("createdAt"),
            Sort.Order.desc("id"));

    private final ExpenseRepository expenseRepository;
    private final CategoryRepository categoryRepository;
    private final Clock clock;
    private final ApplicationEventPublisher events;
    private final AccountCheck accounts;

    public ExpenseService(
            ExpenseRepository expenseRepository,
            CategoryRepository categoryRepository,
            Clock clock,
            ApplicationEventPublisher events) {
        this(expenseRepository, categoryRepository, clock, events, (userId, accountId) -> false);
    }

    @Autowired
    public ExpenseService(
            ExpenseRepository expenseRepository,
            CategoryRepository categoryRepository,
            Clock clock,
            ApplicationEventPublisher events,
            AccountCheck accounts) {
        this.expenseRepository = expenseRepository;
        this.categoryRepository = categoryRepository;
        this.clock = clock;
        this.events = events;
        this.accounts = accounts;
    }

    public static final String ACCOUNT_NOT_FOUND = "Account not found";

    @Transactional
    public ExpenseView create(
            UUID userId,
            Long amountPaise,
            UUID categoryId,
            String description,
            LocalDate expenseDate,
            BudgetType type) {
        return create(userId, amountPaise, categoryId, description, expenseDate, type, null, null);
    }

    // clientId makes the request safe to repeat: the phone sends the same id when it retries an
    // expense saved offline, and gets back the one already stored. A rare race between two
    // copies ends in the unique index (409), and the next retry finds the stored one.
    @Transactional
    public ExpenseView create(
            UUID userId,
            Long amountPaise,
            UUID categoryId,
            String description,
            LocalDate expenseDate,
            BudgetType type,
            UUID clientId,
            PaymentMethod paymentMethod) {
        return create(userId, amountPaise, categoryId, description, expenseDate, type, clientId, paymentMethod, null);
    }

    /** accountId: the account it came out of (net worth), or null. */
    @Transactional
    public ExpenseView create(
            UUID userId,
            Long amountPaise,
            UUID categoryId,
            String description,
            LocalDate expenseDate,
            BudgetType type,
            UUID clientId,
            PaymentMethod paymentMethod,
            UUID accountId) {
        return create(userId, amountPaise, categoryId, description, expenseDate, type, clientId, paymentMethod,
                accountId, true);
    }

    /**
     * CSV import: the same checks, without a budget alert per row. A statement is mostly past
     * spending, and a thousand alert checks at once would crowd out every other request.
     */
    @Transactional
    ExpenseView createImported(UUID userId, Long amountPaise, UUID categoryId, String description,
            LocalDate expenseDate, BudgetType type) {
        return create(userId, amountPaise, categoryId, description, expenseDate, type, null, null, null, false);
    }

    private ExpenseView create(
            UUID userId,
            Long amountPaise,
            UUID categoryId,
            String description,
            LocalDate expenseDate,
            BudgetType type,
            UUID clientId,
            PaymentMethod paymentMethod,
            UUID accountId,
            boolean announce) {
        if (clientId != null) {
            Optional<Expense> existing = expenseRepository.findByUserIdAndClientId(userId, clientId);
            if (existing.isPresent()) {
                return ExpenseView.from(existing.get());
            }
        }

        ValidatedFields validated = validateFields(amountPaise, categoryId, description, expenseDate);

        if (expenseRepository.countByUserId(userId) >= MAX_EXPENSES_PER_USER) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Expense limit reached");
        }

        Category category = categoryRepository.findByIdAndUserId(categoryId, userId)
                .orElseThrow(ExpenseService::categoryNotFound);
        if (category.isArchived()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "This category is archived");
        }

        BudgetType resolvedType = resolveType(category, type);
        Expense expense = new Expense(
                userId,
                categoryId,
                resolvedType,
                validated.amountPaise(),
                validated.expenseDate(),
                validated.description());
        expense.setClientId(clientId);
        expense.setPaymentMethod(paymentMethod);
        expense.setAccountId(checkAccount(userId, accountId));
        ExpenseView saved = ExpenseView.from(expenseRepository.saveAndFlush(expense));
        // Heard only after the transaction commits (budget alerts); a rollback sends nothing.
        if (announce) {
            events.publishEvent(new ExpenseCreated(userId, saved.type(), saved.amountPaise(), saved.expenseDate(),
                    saved.categoryId()));
        }
        return saved;
    }

    @Transactional
    public ExpenseView update(
            UUID userId,
            UUID id,
            Long amountPaise,
            UUID categoryId,
            String description,
            LocalDate expenseDate,
            BudgetType type) {
        return update(userId, id, amountPaise, categoryId, description, expenseDate, type, null);
    }

    @Transactional
    public ExpenseView update(
            UUID userId,
            UUID id,
            Long amountPaise,
            UUID categoryId,
            String description,
            LocalDate expenseDate,
            BudgetType type,
            PaymentMethod paymentMethod) {
        return update(userId, id, amountPaise, categoryId, description, expenseDate, type, paymentMethod, null);
    }

    /** A full replace: leaving accountId out clears it, like paymentMethod. */
    @Transactional
    public ExpenseView update(
            UUID userId,
            UUID id,
            Long amountPaise,
            UUID categoryId,
            String description,
            LocalDate expenseDate,
            BudgetType type,
            PaymentMethod paymentMethod,
            UUID accountId) {
        ValidatedFields validated = validateFields(amountPaise, categoryId, description, expenseDate);

        Expense expense = expenseRepository.findByIdAndUserId(id, userId)
                .orElseThrow(ExpenseService::expenseNotFound);
        Category category = categoryRepository.findByIdAndUserId(categoryId, userId)
                .orElseThrow(ExpenseService::categoryNotFound);

        boolean sameCategory = categoryId.equals(expense.getCategoryId());
        if (category.isArchived() && !sameCategory) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "This category is archived");
        }

        BudgetType resolvedType;
        if (sameCategory && category.getType() != null) {
            // Keep the expense's existing snapshotted type when the category is unchanged.
            if (type != null) {
                throw new ResponseStatusException(
                        HttpStatus.BAD_REQUEST,
                        "Type can only be set for categories without a fixed type");
            }
            resolvedType = expense.getCategoryType();
        } else {
            resolvedType = resolveType(category, type);
        }

        expense.setCategoryId(categoryId);
        expense.setCategoryType(resolvedType);
        expense.setAmountPaise(validated.amountPaise());
        expense.setExpenseDate(validated.expenseDate());
        expense.setDescription(validated.description());
        expense.setPaymentMethod(paymentMethod);
        expense.setAccountId(checkAccount(userId, accountId));

        Expense saved = expenseRepository.saveAndFlush(expense);
        return ExpenseView.from(saved);
    }

    @Transactional
    public void delete(UUID userId, UUID id) {
        if (expenseRepository.deleteByIdAndUserId(id, userId) == 0) {
            throw expenseNotFound();
        }
    }

    // query searches descriptions (contains, ignoring case); type filters by the stored type.
    @Transactional(readOnly = true)
    public ExpensePage list(
            UUID userId,
            LocalDate from,
            LocalDate to,
            UUID categoryId,
            BudgetType type,
            String query,
            int page,
            int size) {
        ExpenseFilter filter = ExpenseFilter.of(userId, from, to, categoryId, type, query);
        if (page < 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Page must be at least 0");
        }
        if (size < 1 || size > 100) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Size must be between 1 and 100");
        }

        Pageable pageable = PageRequest.of(page, size, EXPENSE_SORT);
        Page<Expense> result = expenseRepository.search(filter.userId(), filter.from(), filter.to(),
                filter.categoryId(), filter.type(), filter.descriptionPattern(), pageable);

        List<ExpenseView> items = result.getContent().stream()
                .map(ExpenseView::from)
                .toList();
        long totalPaise = 0;
        List<DayTotal> dayTotals = List.of();
        if (!items.isEmpty()) {
            totalPaise = expenseRepository.sumFiltered(filter.userId(), filter.from(), filter.to(),
                    filter.categoryId(), filter.type(), filter.descriptionPattern());
            Set<LocalDate> dates = new TreeSet<>();
            items.forEach(item -> dates.add(item.expenseDate()));
            dayTotals = expenseRepository.sumByDayIn(filter.userId(), filter.from(), filter.to(),
                    filter.categoryId(), filter.type(), filter.descriptionPattern(), dates).stream()
                    .sorted(Comparator.comparing(DayTotal::date).reversed())
                    .toList();
        }
        return new ExpensePage(
                items,
                result.getNumber(),
                result.getSize(),
                result.getTotalElements(),
                result.getTotalPages(),
                totalPaise,
                dayTotals);
    }

    private record ValidatedFields(long amountPaise, LocalDate expenseDate, String description) {
    }

    private ValidatedFields validateFields(
            Long amountPaise,
            UUID categoryId,
            String description,
            LocalDate expenseDate) {
        if (amountPaise == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Amount is required");
        }
        if (amountPaise < MIN_AMOUNT_PAISE || amountPaise > MAX_AMOUNT_PAISE) {
            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Amount must be between ₹0.01 and ₹10,00,00,000");
        }
        if (categoryId == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Category is required");
        }
        if (description == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Description is required");
        }
        String trimmedDescription = description.trim();
        if (trimmedDescription.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Description is required");
        }
        if (trimmedDescription.length() > 200) {
            throw new ResponseStatusException(
                    HttpStatus.BAD_REQUEST,
                    "Description must be at most 200 characters");
        }

        LocalDate today = LocalDate.now(clock);
        LocalDate effectiveDate = expenseDate != null ? expenseDate : today;
        if (effectiveDate.isAfter(today)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Date cannot be in the future");
        }
        if (effectiveDate.isBefore(MIN_EXPENSE_DATE)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Date is too far in the past");
        }

        return new ValidatedFields(amountPaise, effectiveDate, trimmedDescription);
    }

    private static BudgetType resolveType(Category category, BudgetType requestedType) {
        if (category.getType() != null) {
            if (requestedType != null) {
                throw new ResponseStatusException(
                        HttpStatus.BAD_REQUEST,
                        "Type can only be set for categories without a fixed type");
            }
            return category.getType();
        }
        if (requestedType == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Type is required for this category");
        }
        return requestedType;
    }

    private UUID checkAccount(UUID userId, UUID accountId) {
        if (accountId != null && !accounts.owns(userId, accountId)) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, ACCOUNT_NOT_FOUND);
        }
        return accountId;
    }

    private static ResponseStatusException categoryNotFound() {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "Category not found");
    }

    private static ResponseStatusException expenseNotFound() {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "Expense not found");
    }
}

