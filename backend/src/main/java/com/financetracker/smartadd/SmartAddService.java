package com.financetracker.smartadd;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.stream.Collectors;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.financetracker.category.Category;
import com.financetracker.category.CategoryRepository;
import com.financetracker.common.BudgetType;
import com.financetracker.expense.ExpenseRepository;
import com.financetracker.expense.PaymentMethod;
import com.financetracker.ratelimit.RateLimitExceededException;
import com.financetracker.ratelimit.RateLimiter;
import com.financetracker.smartadd.PaymentTextParser.Item;
import com.financetracker.smartadd.PaymentTextParser.Kind;

import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * Smart add: turns a pasted line or a bank/UPI message into expense drafts that the user checks
 * and saves. Nothing is saved here. The text is read by PaymentTextParser first; the category comes
 * from the user's own history, then from known merchants. Only what that can't settle goes to the
 * AI, with long numbers (accounts, cards, phones, references) masked, within a daily limit per user.
 */
@Service
public class SmartAddService {

    public static final String CREDIT = "Money coming in isn't an expense, so there's nothing to add.";
    public static final String NOT_A_PAYMENT = "This doesn't look like a payment.";
    public static final String UNREADABLE = "Couldn't find an amount. Try something like \"Chai 40\".";
    public static final String NO_PHOTO_AI = "Reading photos needs the AI, which is switched off right now.";
    public static final String PHOTO_LIMIT = "That's a lot of reading for today. Try again tomorrow, or type it in.";
    public static final String PHOTO_UNREADABLE =
            "Couldn't find a payment in that picture. Try a clearer photo of the total, or type it in.";
    public static final String PHOTO_FAILED = "Couldn't read the picture just now. Try again in a minute.";

    /**
     * One expense ready to check. categoryId is null when no category could be guessed.
     * alternativeAmountPaise is set when speech may have turned "for" or "to" into a digit
     * ("254 groceries" for "250 for groceries"): the user picks one.
     */
    public record Draft(long amountPaise, String description, LocalDate expenseDate, UUID categoryId,
            BudgetType type, boolean usedAi, Long alternativeAmountPaise, PaymentMethod paymentMethod) {

        Draft withPaymentMethod(PaymentMethod method) {
            return new Draft(amountPaise, description, expenseDate, categoryId, type, usedAi, alternativeAmountPaise,
                    method);
        }
    }

    /** The drafts, or why there are none. */
    public record Result(List<Draft> drafts, String message) {
    }

    private final ExpenseRepository expenses;
    private final CategoryRepository categories;
    private final AiClient ai;
    private final RateLimiter limiter;
    private final JsonMapper json;
    private final Clock clock;
    private final int dailyLimit;

    public SmartAddService(ExpenseRepository expenses, CategoryRepository categories, AiClient ai,
            RateLimiter limiter, JsonMapper json, Clock clock, @Value("${app.ai.daily-limit}") int dailyLimit) {
        this.expenses = expenses;
        this.categories = categories;
        this.ai = ai;
        this.limiter = limiter;
        this.json = json;
        this.clock = clock;
        this.dailyLimit = dailyLimit;
    }

    @Transactional(readOnly = true)
    public Result read(UUID userId, String text) {
        return read(userId, text, false);
    }

    /** spoken: the text came from speech recognition. */
    @Transactional(readOnly = true)
    public Result read(UUID userId, String text, boolean spoken) {
        LocalDate today = LocalDate.now(clock);
        PaymentTextParser.Result parsed = PaymentTextParser.parse(text, today, spoken);
        if (parsed.kind() == Kind.CREDIT) {
            return new Result(List.of(), CREDIT);
        }
        if (parsed.kind() == Kind.NOT_A_PAYMENT) {
            return new Result(List.of(), NOT_A_PAYMENT);
        }

        // Categories with a type; "Other" needs the user to pick one, so it is never guessed.
        Map<String, Category> byName = new LinkedHashMap<>();
        for (Category category : categories.findAllByUserId(userId)) {
            if (!category.isArchived() && category.getType() != null) {
                byName.put(category.getName().toLowerCase(Locale.ROOT), category);
            }
        }

        List<Draft> drafts = new ArrayList<>();
        for (Item item : parsed.items()) {
            Category category = fromHistory(userId, item.description(), byName)
                    .or(() -> MerchantCategories.guess(item.description())
                            .map(name -> byName.get(name.toLowerCase(Locale.ROOT))))
                    .orElse(null);
            drafts.add(draft(item, category, false));
        }

        // The AI helps when a category is missing, or a description still reads like speech
        // ("you know I coffee with rahul"): it gives the short name, "Coffee with Rahul".
        boolean missing = drafts.isEmpty() || drafts.stream().anyMatch(d -> d.categoryId() == null);
        boolean wordy = drafts.stream().anyMatch(d -> wordy(d.description()));
        if ((missing || wordy) && ai.isEnabled() && !byName.isEmpty() && allowAi(userId)) {
            List<Item> aiItems = new ArrayList<>();
            Map<Item, Category> aiCategories = new LinkedHashMap<>();
            askAi(text, spoken, today, byName, aiItems, aiCategories);
            if (drafts.isEmpty()) {
                for (Item item : aiItems) {
                    drafts.add(draft(item, aiCategories.get(item), true));
                }
            } else {
                // Keep the amounts and dates read without AI; match the AI's items by amount and take
                // a category where one is missing and a name where the text was wordy.
                List<Item> unused = new ArrayList<>(aiItems);
                for (int i = 0; i < drafts.size(); i++) {
                    Draft d = drafts.get(i);
                    boolean needsCategory = d.categoryId() == null;
                    boolean needsName = wordy(d.description());
                    if (!needsCategory && !needsName) {
                        continue;
                    }
                    for (Item item : unused) {
                        boolean sameAmount = item.amountPaise() == d.amountPaise()
                                || Long.valueOf(item.amountPaise()).equals(d.alternativeAmountPaise());
                        if (!sameAmount) {
                            continue;
                        }
                        Category c = needsCategory ? aiCategories.get(item) : null;
                        String name = needsName && !item.description().equals("Expense") ? item.description()
                                : d.description();
                        if (c == null && name.equals(d.description())) {
                            break;
                        }
                        drafts.set(i, new Draft(d.amountPaise(), name, d.expenseDate(),
                                c != null ? c.getId() : d.categoryId(), c != null ? c.getType() : d.type(), true,
                                d.alternativeAmountPaise(), null));
                        unused.remove(item);
                        break;
                    }
                }
            }
        }
        // How it was paid, when the message says: "via UPI", "Card XX1234", "NEFT".
        PaymentMethod method = PaymentTextParser.paymentMethod(text);
        if (method != null) {
            drafts.replaceAll(d -> d.withPaymentMethod(method));
        }
        return new Result(List.copyOf(drafts), drafts.isEmpty() ? UNREADABLE : null);
    }

    /** More than three words is speech rather than a name: "Coffee", "Uber to airport" are fine. */
    static boolean wordy(String description) {
        return description.strip().split("\\s+").length > 3;
    }

    /**
     * A photo of a bill or a screenshot of a payment (UPI app, bank SMS): the AI reads it into
     * expenses, then categories come from the person's history and known merchants where the AI
     * didn't pick one. The picture is sent to the AI and never stored.
     */
    public Result readImage(UUID userId, String mimeType, byte[] image) {
        if (!ai.canReadImages()) {
            return new Result(List.of(), NO_PHOTO_AI);
        }
        if (!allowAi(userId)) {
            return new Result(List.of(), PHOTO_LIMIT);
        }
        LocalDate today = LocalDate.now(clock);
        Map<String, Category> byName = typedCategories(userId);
        String names = byName.values().stream().map(Category::getName).collect(Collectors.joining(", "));
        String system = """
                You read a photo of a bill or receipt, or a screenshot of a payment (a UPI app, a bank SMS
                or email), for an Indian budgeting app. Reply with JSON only, no other text:
                {"expenses":[{"amount": rupees as a number, "description": "short merchant or item name",\
                 "date": "YYYY-MM-DD", "category": "one of the categories or null"}]}
                Categories: %s.
                Today is %s. Without a date in the picture, use today.
                A bill or receipt is ONE expense: the final total actually paid (after taxes, tips and
                discounts), named after the shop or restaurant. A payment screenshot is one expense per
                payment shown. Only money the person paid: skip money received, refunds, cashback,
                balances and failed or pending payments. If there is no payment, reply {"expenses":[]}.
                Descriptions: at most 40 characters, no account, card, phone, UPI or reference numbers."""
                .formatted(names, today);
        Optional<String> answer = ai.completeWithImage(system, "Read the payment in this picture.", mimeType, image, 400);
        if (answer.isEmpty()) {
            return new Result(List.of(), PHOTO_FAILED);
        }
        List<Item> items = new ArrayList<>();
        Map<Item, Category> chosen = new LinkedHashMap<>();
        parseAnswer(answer.get(), today, byName, items, chosen);
        List<Draft> drafts = new ArrayList<>();
        for (Item item : items) {
            Category category = Optional.ofNullable(chosen.get(item))
                    .or(() -> fromHistory(userId, item.description(), byName))
                    .or(() -> MerchantCategories.guess(item.description())
                            .map(name -> byName.get(name.toLowerCase(Locale.ROOT))))
                    .orElse(null);
            drafts.add(draft(item, category, true));
        }
        return new Result(List.copyOf(drafts), drafts.isEmpty() ? PHOTO_UNREADABLE : null);
    }

    // Categories with a type, by lower-case name; "Other" needs the user to pick one, so it is never guessed.
    private Map<String, Category> typedCategories(UUID userId) {
        Map<String, Category> byName = new LinkedHashMap<>();
        for (Category category : categories.findAllByUserId(userId)) {
            if (!category.isArchived() && category.getType() != null) {
                byName.put(category.getName().toLowerCase(Locale.ROOT), category);
            }
        }
        return byName;
    }

    private Optional<Category> fromHistory(UUID userId, String description, Map<String, Category> byName) {
        return expenses.findFirstByUserIdAndDescriptionIgnoreCaseOrderByExpenseDateDescCreatedAtDesc(userId, description)
                .flatMap(e -> byName.values().stream().filter(c -> c.getId().equals(e.getCategoryId())).findFirst());
    }

    private static Draft draft(Item item, Category category, boolean usedAi) {
        return new Draft(item.amountPaise(), item.description(), item.date(),
                category == null ? null : category.getId(), category == null ? null : category.getType(), usedAi,
                item.alternativePaise(), null);
    }

    private boolean allowAi(UUID userId) {
        try {
            limiter.consume("ai-user", userId.toString(), dailyLimit, java.time.Duration.ofDays(1));
            return true;
        } catch (RateLimitExceededException e) {
            return false;
        }
    }

    private void askAi(String text, boolean spoken, LocalDate today, Map<String, Category> byName, List<Item> items,
            Map<Item, Category> chosen) {
        String names = byName.values().stream().map(Category::getName).collect(Collectors.joining(", "));
        String system = """
                You turn a person's note or a bank/UPI message into expenses for an Indian budgeting app.
                Reply with JSON only, no other text:
                {"expenses":[{"amount": rupees as a number, "description": "short merchant or item name",\
                 "date": "YYYY-MM-DD", "category": "one of the categories or null"}]}
                Categories: %s.
                Today is %s. "yesterday" means the day before. Without a date, use today.
                Only money the person spent: skip credits, refunds, cashback, OTPs and balances.
                Descriptions: just the item or merchant, like "Coffee", "Uber" or "Groceries at DMart". Leave out
                talk such as "okay", "so", "I paid for", "that was", "it came to". At most 40 characters, no
                account, card, phone or reference numbers.
                If there is no expense, reply {"expenses":[]}.""".formatted(names, today)
                + (spoken ? """

                This was spoken and turned into text, so "for" can appear as 4 and "to" as 2 \
                ("paid 254 groceries" means 250 for groceries). Use the amount the person most likely said."""
                        : "");
        Optional<String> answer = ai.complete(system, mask(text), 400);
        if (answer.isEmpty()) {
            return;
        }
        parseAnswer(answer.get(), today, byName, items, chosen);
    }

    /** Long numbers (accounts, cards, phones, UPI references) never leave the server. */
    static String mask(String text) {
        return text.replaceAll("\\d{8,}", "XXXX");
    }

    // The JSON object in the reply (some models wrap it in fences or add a sentence), checked field by field.
    void parseAnswer(String reply, LocalDate today, Map<String, Category> byName, List<Item> items,
            Map<Item, Category> chosen) {
        int start = reply.indexOf('{');
        int end = reply.lastIndexOf('}');
        if (start < 0 || end <= start) {
            return;
        }
        JsonNode list;
        try {
            list = json.readTree(reply.substring(start, end + 1)).path("expenses");
        } catch (JacksonException e) {
            return;
        }
        for (JsonNode node : list) {
            if (items.size() == PaymentTextParser.MAX_ITEMS) {
                break;
            }
            Optional<Long> paise = node.path("amount").isNumber()
                    ? toPaise(node.path("amount").decimalValue())
                    : PaymentTextParser.toPaise(text(node.path("amount")));
            if (paise.isEmpty()) {
                continue;
            }
            String description = text(node.path("description")).replaceAll("\\d{6,}", "").strip();
            if (description.isEmpty()) {
                description = "Expense";
            }
            if (description.length() > 60) {
                description = description.substring(0, 60).strip();
            }
            Item item = new Item(paise.get(), description, date(text(node.path("date")), today));
            items.add(item);
            String category = text(node.path("category"));
            Category c = byName.get(category.toLowerCase(Locale.ROOT).strip());
            if (c != null) {
                chosen.put(item, c);
            }
        }
    }

    private static String text(JsonNode node) {
        return node.isValueNode() && !node.isNull() ? node.asText() : "";
    }

    private static Optional<Long> toPaise(BigDecimal rupees) {
        try {
            long paise = rupees.movePointRight(2).setScale(0, java.math.RoundingMode.HALF_UP).longValueExact();
            return paise > 0 && paise <= PaymentTextParser.MAX_PAISE ? Optional.of(paise) : Optional.empty();
        } catch (ArithmeticException e) {
            return Optional.empty();
        }
    }

    private static LocalDate date(String text, LocalDate today) {
        try {
            LocalDate date = LocalDate.parse(text);
            return date.isAfter(today) || date.isBefore(today.minusYears(1)) ? today : date;
        } catch (DateTimeParseException e) {
            return today;
        }
    }
}
