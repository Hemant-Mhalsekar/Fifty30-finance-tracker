package com.financetracker.ask;

import java.time.Clock;
import java.time.Duration;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import java.util.stream.Collectors;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;

import com.financetracker.category.Category;
import com.financetracker.category.CategoryRepository;
import com.financetracker.common.BudgetType;
import com.financetracker.cycle.CycleRepository;
import com.financetracker.cycle.CycleService;
import com.financetracker.cycle.CycleView;
import com.financetracker.expense.CategorySpend;
import com.financetracker.expense.DescriptionSpend;
import com.financetracker.expense.ExpenseRepository;
import com.financetracker.notification.Rupees;
import com.financetracker.ratelimit.RateLimitExceededException;
import com.financetracker.ratelimit.RateLimiter;
import com.financetracker.smartadd.AiClient;

import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * Ask Fifty30: a question in plain words ("How much did I spend on Swiggy this month?") becomes a
 * search over the person's expenses. The AI only turns the question into a filter (dates, a
 * category, a type, words in the description, an optional breakdown); Fifty30 checks every part
 * of it, runs the search and writes the answer from the numbers itself. The AI never sees an
 * expense or an amount.
 */
@Service
public class AskService {

    /** The filter that was used, so the client can open the same expenses. */
    public record Filter(LocalDate from, LocalDate to, UUID categoryId, BudgetType type, String search) {
    }

    /** One row of a breakdown: a category or a payee/item. */
    public record Part(String label, long totalPaise, long count) {
    }

    /** answer is set when the question was understood; otherwise message says why not. */
    public record Result(String answer, String message, Filter filter, long totalPaise, long count,
            List<Part> breakdown, boolean usedAi) {

        static Result message(String message) {
            return new Result(null, message, null, 0, 0, List.of(), false);
        }
    }

    enum Breakdown { NONE, CATEGORY, PLACE }

    public static final String NO_AI = "Ask needs the AI, which is switched off right now. Use the filters on Expenses instead.";
    public static final String TOO_MANY = "That's a lot of questions for today. Try again tomorrow, or use the filters on Expenses.";
    public static final String NOT_UNDERSTOOD =
            "Couldn't turn that into a search. Try \"How much did I spend on Swiggy this month?\"";
    public static final String AI_FAILED = "Couldn't work that out just now. Try again in a minute.";

    static final int MAX_SEARCH = 50;
    static final int BREAKDOWN_ROWS = 5;
    static final LocalDate EARLIEST = LocalDate.of(2000, 1, 1);

    private static final DateTimeFormatter DAY = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.ENGLISH);
    private static final DateTimeFormatter DAY_MONTH = DateTimeFormatter.ofPattern("d MMM", Locale.ENGLISH);

    private final CycleService cycleService;
    private final CycleRepository cycles;
    private final CategoryRepository categories;
    private final ExpenseRepository expenses;
    private final AiClient ai;
    private final RateLimiter limiter;
    private final JsonMapper json;
    private final Clock clock;
    private final int dailyLimit;

    public AskService(CycleService cycleService, CycleRepository cycles, CategoryRepository categories,
            ExpenseRepository expenses, AiClient ai, RateLimiter limiter, JsonMapper json, Clock clock,
            @Value("${app.ai.daily-limit}") int dailyLimit) {
        this.cycleService = cycleService;
        this.cycles = cycles;
        this.categories = categories;
        this.expenses = expenses;
        this.ai = ai;
        this.limiter = limiter;
        this.json = json;
        this.clock = clock;
        this.dailyLimit = dailyLimit;
    }

    // No transaction around it: the AI can take seconds and must not hold a database connection.
    public Result ask(UUID userId, String question) {
        CycleView current = cycleService.getCurrent(userId);
        if (!ai.isEnabled()) {
            return Result.message(NO_AI);
        }
        try {
            limiter.consume("ai-user", userId.toString(), dailyLimit, Duration.ofDays(1));
        } catch (RateLimitExceededException e) {
            return Result.message(TOO_MANY);
        }
        LocalDate today = LocalDate.now(clock);
        Optional<CycleView> last = cycles.findContaining(userId, current.periodStart().minusDays(1)).map(CycleView::from);
        List<Category> mine = categories.findAllByUserId(userId);

        String system = """
                You turn a question about a person's spending into a search for an Indian budgeting app.
                Reply with JSON only, no other text:
                {"understood": true or false, "from": "YYYY-MM-DD" or null, "to": "YYYY-MM-DD" or null,
                 "category": one of the categories or null, "type": "NEED", "WANT", "INVESTMENT" or null,
                 "search": a payee or item to look for in descriptions (like "swiggy" or "petrol") or null,
                 "breakdown": "none", "category" (spending per category) or "place" (per payee or item)}
                Today is %s. This pay cycle runs %s to %s.%s
                "This month" means this pay cycle; "last month" means the last pay cycle. Without a time
                in the question, use this pay cycle. Categories: %s.
                Use "category" only for one of those names; anything else (a shop, an app, an item) goes
                in "search". "Where did my money go" or "what did I spend most on" asks for a breakdown.
                If it isn't a question about the person's own spending, reply {"understood": false}.
                Never answer the question yourself."""
                .formatted(today, current.periodStart(), current.periodEnd(),
                        last.map(c -> " The last pay cycle ran %s to %s.".formatted(c.periodStart(), c.periodEnd()))
                                .orElse(""),
                        mine.stream().map(c -> c.getName() + (c.getType() == null ? "" : " (" + c.getType() + ")"))
                                .collect(Collectors.joining(", ")));
        Optional<String> reply = ai.complete(system, question.replaceAll("\\d{8,}", "XXXX"), 200);
        if (reply.isEmpty()) {
            return Result.message(AI_FAILED);
        }
        Optional<Plan> plan = plan(reply.get(), today, current, mine);
        return plan.map(p -> run(userId, p)).orElseGet(() -> Result.message(NOT_UNDERSTOOD));
    }

    /** The checked search: every field the AI gave is validated, anything off is dropped or defaulted. */
    record Plan(LocalDate from, LocalDate to, Category category, BudgetType type, String search, Breakdown breakdown) {
    }

    Optional<Plan> plan(String reply, LocalDate today, CycleView current, List<Category> mine) {
        int start = reply.indexOf('{');
        int end = reply.lastIndexOf('}');
        if (start < 0 || end <= start) {
            return Optional.empty();
        }
        JsonNode node;
        try {
            node = json.readTree(reply.substring(start, end + 1));
        } catch (JacksonException e) {
            return Optional.empty();
        }
        JsonNode understood = node.path("understood");
        if (!understood.isBoolean() || !understood.booleanValue()) {
            return Optional.empty();
        }
        LocalDate from = date(node.path("from"));
        LocalDate to = date(node.path("to"));
        if (to == null || to.isAfter(today)) {
            to = today;
        }
        if (from == null) {
            // No start: this pay cycle, or the month of the end date when that is earlier.
            from = current.periodStart().isAfter(to) ? to.withDayOfMonth(1) : current.periodStart();
        }
        if (from.isBefore(EARLIEST)) {
            from = EARLIEST;
        }
        if (from.isAfter(to)) {
            from = to;
        }

        String categoryName = text(node.path("category"));
        Category category = mine.stream()
                .filter(c -> c.getName().equalsIgnoreCase(categoryName))
                .findFirst()
                .orElse(null);
        BudgetType type = null;
        try {
            String t = text(node.path("type"));
            type = t.isEmpty() ? null : BudgetType.valueOf(t.toUpperCase(Locale.ROOT));
        } catch (IllegalArgumentException e) {
            type = null;
        }
        if (category != null && category.getType() != null) {
            type = null;
        }
        String search = text(node.path("search")).replaceAll("[%_!]", " ").strip();
        if (search.length() > MAX_SEARCH || (category != null && search.equalsIgnoreCase(category.getName()))) {
            search = "";
        }
        Breakdown breakdown = switch (text(node.path("breakdown")).toLowerCase(Locale.ROOT)) {
            case "category" -> Breakdown.CATEGORY;
            case "place" -> Breakdown.PLACE;
            default -> Breakdown.NONE;
        };
        // A breakdown covers everything in the dates; with a category or words it would mislead.
        if (category != null || !search.isEmpty()) {
            breakdown = Breakdown.NONE;
        }
        return Optional.of(new Plan(from, to, category, type, search.isEmpty() ? null : search, breakdown));
    }

    Result run(UUID userId, Plan p) {
        UUID categoryId = p.category() == null ? null : p.category().getId();
        String pattern = p.search() == null ? null
                : "%" + p.search().toLowerCase(Locale.ROOT) + "%";
        long total;
        long count;
        List<CategorySpend> byCategory = null;
        if (categoryId == null && p.type() == null && pattern == null) {
            // "How much did I spend": needs and wants, not money put into investments.
            byCategory = expenses.sumByCategory(userId, p.from(), p.to());
            total = byCategory.stream().filter(c -> c.type() != BudgetType.INVESTMENT)
                    .mapToLong(CategorySpend::spentPaise).sum();
            count = byCategory.stream().filter(c -> c.type() != BudgetType.INVESTMENT)
                    .mapToLong(CategorySpend::expenseCount).sum();
        } else {
            total = expenses.sumFiltered(userId, p.from(), p.to(), categoryId, p.type(), pattern);
            count = expenses.search(userId, p.from(), p.to(), categoryId, p.type(), pattern, PageRequest.of(0, 1))
                    .getTotalElements();
        }

        List<Part> parts = new ArrayList<>();
        if (p.breakdown() == Breakdown.CATEGORY) {
            if (byCategory == null) {
                byCategory = expenses.sumByCategory(userId, p.from(), p.to());
            }
            for (CategorySpend c : byCategory) {
                if (p.type() == null ? c.type() != BudgetType.INVESTMENT : c.type() == p.type()) {
                    parts.add(new Part(c.name(), c.spentPaise(), c.expenseCount()));
                }
            }
        } else if (p.breakdown() == Breakdown.PLACE) {
            for (DescriptionSpend d : expenses.sumByDescription(userId, p.from(), p.to(),
                    PageRequest.of(0, BREAKDOWN_ROWS))) {
                parts.add(new Part(d.description(), d.spentPaise(), d.expenseCount()));
            }
        }
        if (parts.size() > BREAKDOWN_ROWS) {
            parts = parts.subList(0, BREAKDOWN_ROWS);
        }
        return new Result(answer(p, total, count, parts), null,
                new Filter(p.from(), p.to(), categoryId, p.type(), p.search()), total, count, List.copyOf(parts), true);
    }

    /** The answer, written from Fifty30's own numbers. */
    static String answer(Plan p, long total, long count, List<Part> parts) {
        String what = p.search() != null ? "on \"" + p.search() + "\""
                : p.category() != null ? "on " + p.category().getName()
                : p.type() == BudgetType.NEED ? "on needs"
                : p.type() == BudgetType.WANT ? "on wants"
                : p.type() == BudgetType.INVESTMENT ? "on investments"
                : "on needs and wants";
        boolean investing = p.type() == BudgetType.INVESTMENT
                || (p.category() != null && p.category().getType() == BudgetType.INVESTMENT);
        String range = range(p.from(), p.to());
        if (count == 0) {
            return "Nothing logged %s %s.".formatted(what, range);
        }
        String sentence = "You %s %s %s %s, across %d %s.".formatted(investing ? "invested" : "spent",
                Rupees.format(total), what, range, count, count == 1 ? "expense" : "expenses");
        if (!parts.isEmpty()) {
            sentence += " Most went to " + parts.stream().limit(3)
                    .map(x -> "%s (%s)".formatted(x.label(), Rupees.format(x.totalPaise())))
                    .collect(Collectors.joining(", ")) + ".";
        }
        return sentence;
    }

    static String range(LocalDate from, LocalDate to) {
        if (from.equals(to)) {
            return "on " + from.format(DAY);
        }
        return "from %s to %s".formatted(from.getYear() == to.getYear() ? from.format(DAY_MONTH) : from.format(DAY),
                to.format(DAY));
    }

    private static LocalDate date(JsonNode node) {
        try {
            String text = text(node);
            return text.isEmpty() ? null : LocalDate.parse(text);
        } catch (DateTimeParseException e) {
            return null;
        }
    }

    private static String text(JsonNode node) {
        return node.isValueNode() && !node.isNull() ? node.asText().strip() : "";
    }
}
