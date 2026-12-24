package com.financetracker.smartadd;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.Month;
import java.time.format.TextStyle;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import com.financetracker.expense.PaymentMethod;

/**
 * Reads expenses out of text without any AI: a bank or UPI message ("Rs.450.00 debited from A/c
 * XX1234 on 21-12-26 to VPA zomato@hdfcbank") or a quick line ("chai 40, uber 230 yesterday").
 * Indian bank messages follow a handful of shapes, which this covers; anything it can't read is
 * left for the AI fallback.
 */
public final class PaymentTextParser {

    public enum Kind {
        /** One or more expenses were read. */
        EXPENSES,
        /** Money came in (a salary, a refund): nothing to log. */
        CREDIT,
        /** A one-time password or another message that isn't a payment. */
        NOT_A_PAYMENT,
        /** Couldn't find an amount: the AI may do better. */
        UNREADABLE
    }

    /**
     * One expense. alternativePaise is set when the amount may have been misheard (see
     * {@link #misheardAlternative}): the user is asked which one they meant.
     */
    public record Item(long amountPaise, String description, LocalDate date, Long alternativePaise) {
        public Item(long amountPaise, String description, LocalDate date) {
            this(amountPaise, description, date, null);
        }
    }

    public record Result(Kind kind, List<Item> items) {
        static Result of(Kind kind) {
            return new Result(kind, List.of());
        }
    }

    static final int MAX_ITEMS = 10;
    // Above ₹10 crore is a typo or not an expense (the same limit as an expense).
    static final long MAX_PAISE = 1_000_000_000L;

    private static final Pattern AMOUNT_WITH_CURRENCY = Pattern.compile(
            "(?:₹|\\brs\\.?|\\binr)\\s*([0-9][0-9,]*(?:\\.[0-9]{1,2})?)", Pattern.CASE_INSENSITIVE);
    private static final Pattern DEBIT = Pattern.compile(
            "\\b(debited|debit|spent|paid|sent|withdrawn|purchase|txn|transaction|transferred|trf)\\b",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern CREDIT = Pattern.compile(
            "\\b(credited|received|refund(?:ed)?|cashback|deposited)\\b", Pattern.CASE_INSENSITIVE);
    private static final Pattern OTP = Pattern.compile(
            "\\b(otp|one[ -]time password|verification code)\\b", Pattern.CASE_INSENSITIVE);
    // Words only a bank writes. "Spent" and "paid" alone are not enough: people say "I spent Rs 100".
    private static final Pattern BANK_WORDS = Pattern.compile(
            "\\b(debited|debit|withdrawn|purchase|txn|transaction|transferred|trf)\\b", Pattern.CASE_INSENSITIVE);
    // A UPI app's own notification: "Paid ₹230 to Uber", "₹450 paid to Zomato".
    private static final Pattern UPI_APP = Pattern.compile(
            "^\\s*(?:(?:paid|sent)\\s+(?:₹|rs\\.?|inr)\\s*[0-9][0-9,]*(?:\\.[0-9]{1,2})?"
                    + "|(?:₹|rs\\.?|inr)\\s*[0-9][0-9,]*(?:\\.[0-9]{1,2})?\\s+(?:paid|sent))\\s+to\\s+\\S",
            Pattern.CASE_INSENSITIVE);
    // "100 + 250": added up before reading, so "Rs 100 + 250 on Burger King" is one ₹350 expense.
    private static final Pattern SUM = Pattern.compile(
            "[0-9][0-9,]*(?:\\.[0-9]{1,2})?(?:\\s*\\+\\s*(?:₹|rs\\.?\\s*)?[0-9][0-9,]*(?:\\.[0-9]{1,2})?)+",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern AND = Pattern.compile("\\s+(?:and|&|plus)\\s+", Pattern.CASE_INSENSITIVE);
    private static final Pattern MESSAGE_HINT = Pattern.compile(
            "\\b(a/c|acct|account|upi|vpa|card|avl|bal|ref)\\b", Pattern.CASE_INSENSITIVE);

    private static final Pattern VPA = Pattern.compile("\\b(?:to\\s+)?vpa\\s+([a-z0-9._-]+)@", Pattern.CASE_INSENSITIVE);
    private static final Pattern UPI_ID = Pattern.compile("\\bto\\s+([a-z0-9._-]+)@[a-z]+", Pattern.CASE_INSENSITIVE);
    private static final Pattern PAYEE = Pattern.compile(
            "\\b(?:paid to|sent to|txn to|trf to|transferred to|to)\\s+([a-z0-9&'. -]{2,40}?)"
                    + "(?=\\s+(?:on|ref|upi|via|using|from|avl|for)\\b|[.,;:]|\\s*$)",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern AT_MERCHANT = Pattern.compile(
            "\\bat\\s+([a-z0-9&'. -]{2,40}?)(?=\\s+(?:on|ref|avl|via|using)\\b|[.,;:]|\\s*$)", Pattern.CASE_INSENSITIVE);

    // 21-12-26, 21/12/2026, 21.12.26
    private static final Pattern NUMERIC_DATE = Pattern.compile("\\b(\\d{1,2})[-/.](\\d{1,2})[-/.](\\d{2}|\\d{4})\\b");
    // 21-Dec-26, 21Dec26, 21 Dec 2026, 21 Dec
    private static final Pattern NAMED_DATE = Pattern.compile(
            "\\b(\\d{1,2})[ -]?(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[ -]?(\\d{2}|\\d{4})?\\b",
            Pattern.CASE_INSENSITIVE);

    private static final Pattern NUMBER = Pattern.compile("(?:₹|\\brs\\.?|\\binr)?\\s*([0-9][0-9,]*(?:\\.[0-9]{1,2})?)\\b",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern FILLER = Pattern.compile(
            "\\b(today|yesterday|rs\\.?|inr|rupees?|bucks|for|on|paid|spent|bought|got|a|an)\\b|₹", Pattern.CASE_INSENSITIVE);

    // Said out loud, a line comes wrapped in talk: "okay so I paid for chai, that was 40".
    // These words are dropped only from the start and end, so "Chai and samosa" keeps its "and".
    private static final Pattern LEADING_TALK = Pattern.compile(
            "^(?:(?:ok(?:ay)?|so|um+|uh+|hmm+|well|like|and|also|then|just|i|i've|i'd|i'm|we|we've|my|me|today|yesterday"
                    + "|have|had|did|took|gave|give|the|some|to|add|added|adding|pay|paying|spend|spending|buy|buying"
                    + "|put|log|logged|enter|entered)\\s+)+",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern TRAILING_TALK = Pattern.compile(
            "(?:\\s+(?:that|it|this|which|was|is|were|cost|costs|came|comes|to|about|around|worth|only|total|of|and"
                    + "|then|so|okay|ok|just|the|me|for))+$",
            Pattern.CASE_INSENSITIVE);

    private PaymentTextParser() {
    }

    private static final Pattern UPI_WORDS = Pattern.compile(
            "\\b(upi|vpa|gpay|google pay|phonepe|paytm|bhim)\\b|@(ok\\w+|ybl|ibl|axl|paytm|upi)\\b",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern CARD_WORDS = Pattern.compile(
            "\\b(credit card|debit card|cc)\\b|\\bcard\\s+(?:no\\.?\\s*)?(?:ending|x{2,}|\\*{2,}|\\d{4})",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern BANK_TRANSFER = Pattern.compile(
            "\\b(neft|imps|rtgs|net ?banking|bank transfer)\\b", Pattern.CASE_INSENSITIVE);
    private static final Pattern CASH_WORDS = Pattern.compile("\\b(cash|in cash)\\b", Pattern.CASE_INSENSITIVE);

    /**
     * How the payment was made, when the text says: a UPI app or handle, a card, a bank transfer or
     * cash. Null when it doesn't; never a guess from the merchant.
     */
    public static PaymentMethod paymentMethod(String text) {
        if (text == null) {
            return null;
        }
        if (UPI_WORDS.matcher(text).find() || UPI_APP.matcher(text).find()) {
            return PaymentMethod.UPI;
        }
        if (CARD_WORDS.matcher(text).find()) {
            return PaymentMethod.CARD;
        }
        if (BANK_TRANSFER.matcher(text).find()) {
            return PaymentMethod.BANK;
        }
        if (CASH_WORDS.matcher(text).find()) {
            return PaymentMethod.CASH;
        }
        return null;
    }

    public static Result parse(String text, LocalDate today) {
        return parse(text, today, false);
    }

    /** spoken: the text came from speech recognition, which can hear "for" as 4 and "to" as 2. */
    public static Result parse(String text, LocalDate today, boolean spoken) {
        String trimmed = text == null ? "" : text.strip();
        if (trimmed.isEmpty()) {
            return Result.of(Kind.UNREADABLE);
        }
        if (OTP.matcher(trimmed).find()) {
            return Result.of(Kind.NOT_A_PAYMENT);
        }
        if (looksLikeMessage(trimmed)) {
            return parseMessage(trimmed, today);
        }
        return parseQuickLine(trimmed, today, spoken);
    }

    static boolean looksLikeMessage(String text) {
        return AMOUNT_WITH_CURRENCY.matcher(text).find()
                && (BANK_WORDS.matcher(text).find() || CREDIT.matcher(text).find() || MESSAGE_HINT.matcher(text).find()
                        || UPI_APP.matcher(text).find());
    }

    // ---- bank and UPI messages ----

    private static Result parseMessage(String text, LocalDate today) {
        boolean debit = DEBIT.matcher(text).find();
        if (CREDIT.matcher(text).find() && !debit) {
            return Result.of(Kind.CREDIT);
        }
        if (!debit) {
            return Result.of(Kind.NOT_A_PAYMENT);
        }
        Matcher amount = AMOUNT_WITH_CURRENCY.matcher(text);
        if (!amount.find()) {
            return Result.of(Kind.UNREADABLE);
        }
        Optional<Long> paise = toPaise(amount.group(1));
        if (paise.isEmpty()) {
            return Result.of(Kind.UNREADABLE);
        }
        String payee = payee(text);
        return new Result(Kind.EXPENSES,
                List.of(new Item(paise.get(), payee == null ? "UPI payment" : payee, messageDate(text, today))));
    }

    private static String payee(String text) {
        for (Pattern pattern : List.of(VPA, UPI_ID)) {
            Matcher m = pattern.matcher(text);
            if (m.find()) {
                String handle = cleanHandle(m.group(1));
                if (handle != null) {
                    return handle;
                }
            }
        }
        for (Pattern pattern : List.of(PAYEE, AT_MERCHANT)) {
            Matcher m = pattern.matcher(text);
            while (m.find()) {
                String name = cleanName(m.group(1));
                if (name != null) {
                    return name;
                }
            }
        }
        return null;
    }

    // "zomato" → "Zomato", "paytm-qr12345" → "Paytm", "9876543210" → nothing (a phone number).
    static String cleanHandle(String handle) {
        String letters = handle.replaceAll("[._-]?(qr)?\\d+.*$", "").replaceAll("[._-]+", " ").strip();
        if (letters.length() < 2 || letters.chars().noneMatch(Character::isLetter)) {
            return null;
        }
        return titleCase(letters);
    }

    static String cleanName(String raw) {
        String name = raw.replaceAll("(?i)\\b(vpa|a/c|ac|acct|account|your|the|mr|mrs|ms)\\b", " ")
                .replaceAll("(?i)\\bx+\\d+\\b|\\d{4,}", " ")
                .replaceAll("\\s+", " ")
                .strip();
        if (name.length() < 2 || name.chars().noneMatch(Character::isLetter)) {
            return null;
        }
        return titleCase(name.length() > 40 ? name.substring(0, 40).strip() : name);
    }

    private static LocalDate messageDate(String text, LocalDate today) {
        LocalDate date = null;
        Matcher numeric = NUMERIC_DATE.matcher(text);
        if (numeric.find()) {
            date = safeDate(year(numeric.group(3), today), Integer.parseInt(numeric.group(2)),
                    Integer.parseInt(numeric.group(1)));
        }
        if (date == null) {
            Matcher named = NAMED_DATE.matcher(text);
            if (named.find()) {
                int month = monthOf(named.group(2));
                String y = named.group(3);
                date = safeDate(y == null ? today.getYear() : year(y, today), month, Integer.parseInt(named.group(1)));
                // "21 Dec" seen in January means last December.
                if (date != null && y == null && date.isAfter(today)) {
                    date = date.minusYears(1);
                }
            }
        }
        return sensible(date, today);
    }

    // ---- quick lines: "chai 40, uber 230 yesterday" ----

    private static Result parseQuickLine(String text, LocalDate today, boolean spoken) {
        List<Item> items = new ArrayList<>();
        for (String part : pieces(addUp(text))) {
            String piece = part.strip();
            if (piece.isEmpty()) {
                continue;
            }
            Matcher m = NUMBER.matcher(piece);
            String amountText = null;
            int start = -1;
            int end = -1;
            while (m.find()) {
                // The last number is the amount: "2 samosas 40".
                amountText = m.group(1);
                start = m.start();
                end = m.end();
            }
            if (amountText == null) {
                continue;
            }
            Optional<Long> paise = toPaise(amountText);
            if (paise.isEmpty()) {
                continue;
            }
            String rest = (piece.substring(0, start) + " " + piece.substring(end));
            String lower = rest.toLowerCase(Locale.ROOT);
            LocalDate date = lower.contains("yesterday") ? today.minusDays(1) : today;
            String description = FILLER.matcher(rest).replaceAll(" ").replaceAll("[^\\p{L}\\p{N}&' -]", " ")
                    .replaceAll("\\s+", " ").strip();
            description = TRAILING_TALK.matcher(LEADING_TALK.matcher(description).replaceFirst("")).replaceFirst("")
                    .strip();
            if (description.isEmpty()) {
                description = "Expense";
            }
            Long alternative = spoken ? misheardAlternative(amountText, piece.substring(end)) : null;
            items.add(new Item(paise.get(), capitalise(description.length() > 60 ? description.substring(0, 60).strip()
                    : description), date, alternative));
            if (items.size() == MAX_ITEMS) {
                break;
            }
        }
        return items.isEmpty() ? Result.of(Kind.UNREADABLE) : new Result(Kind.EXPENSES, List.copyOf(items));
    }

    // Words that can follow an amount without a "for" or "to" having been swallowed.
    private static final Pattern AFTER_AMOUNT_OK = Pattern.compile(
            "^\\s*(?:rs\\.?|inr|rupees?|bucks|only|for|to|too|and|yesterday|today|at|on|in|each|per)\\b",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern WORD_NEXT = Pattern.compile("^\\s+\\p{L}");

    /**
     * Speech recognition hears "two fifty for groceries" as "254 groceries", and "sent 500 to Rahul"
     * as "5002 Rahul". When a spoken whole amount ends in 4 or 2, a word follows it straight away (no
     * "for" or "to" left), the amount with that digit as 0 is offered too. Never swapped silently:
     * ₹254 can be right.
     */
    static Long misheardAlternative(String amountText, String after) {
        String digits = amountText.replace(",", "");
        if (!digits.matches("\\d{2,}") || !WORD_NEXT.matcher(after).find()
                || AFTER_AMOUNT_OK.matcher(after).find()) {
            return null;
        }
        char last = digits.charAt(digits.length() - 1);
        if (last != '4' && last != '2') {
            return null;
        }
        // "254" → 250: the 4 was "for", so the amount said ended in 0.
        long rupees = Long.parseLong(digits.substring(0, digits.length() - 1)) * 10;
        if (rupees <= 0) {
            return null;
        }
        long paise = rupees * 100;
        return paise <= MAX_PAISE ? paise : null;
    }

    /** "100 + 250" → "350" (whole sums only; anything unreadable is left as written). */
    static String addUp(String text) {
        Matcher m = SUM.matcher(text);
        StringBuilder out = new StringBuilder();
        while (m.find()) {
            BigDecimal total = BigDecimal.ZERO;
            for (String n : m.group().split("\\+")) {
                String digits = n.replaceAll("(?i)rs\\.?|₹|,|\\s", "");
                total = total.add(new BigDecimal(digits));
            }
            m.appendReplacement(out, Matcher.quoteReplacement(total.stripTrailingZeros().toPlainString()));
        }
        m.appendTail(out);
        return out.toString();
    }

    /**
     * The items in a line: split on commas, semicolons and new lines, and on "and" when every side
     * has its own amount ("chai 40 and samosa 30" is two; "chai and samosa 60" is one).
     */
    static List<String> pieces(String text) {
        List<String> out = new ArrayList<>();
        for (String part : text.split("[,;\\n]+")) {
            String[] sides = AND.split(part);
            boolean eachHasAmount = sides.length > 1;
            for (String side : sides) {
                eachHasAmount &= side.matches(".*[0-9].*");
            }
            if (eachHasAmount) {
                out.addAll(List.of(sides));
            } else {
                out.add(part);
            }
        }
        return out;
    }

    // ---- helpers ----

    static Optional<Long> toPaise(String amount) {
        try {
            BigDecimal rupees = new BigDecimal(amount.replace(",", ""));
            long paise = rupees.movePointRight(2).longValueExact();
            return paise > 0 && paise <= MAX_PAISE ? Optional.of(paise) : Optional.empty();
        } catch (NumberFormatException | ArithmeticException e) {
            return Optional.empty();
        }
    }

    private static int year(String y, LocalDate today) {
        int value = Integer.parseInt(y);
        return value < 100 ? today.getYear() / 100 * 100 + value : value;
    }

    private static int monthOf(String name) {
        for (Month month : Month.values()) {
            if (month.getDisplayName(TextStyle.SHORT, Locale.ENGLISH).equalsIgnoreCase(name.substring(0, 3))) {
                return month.getValue();
            }
        }
        return 1;
    }

    private static LocalDate safeDate(int year, int month, int day) {
        try {
            return LocalDate.of(year, month, day);
        } catch (java.time.DateTimeException e) {
            return null;
        }
    }

    // A date in the future or more than a year back is a misread: use today.
    private static LocalDate sensible(LocalDate date, LocalDate today) {
        if (date == null || date.isAfter(today) || date.isBefore(today.minusYears(1))) {
            return today;
        }
        return date;
    }

    static String titleCase(String text) {
        StringBuilder out = new StringBuilder();
        for (String word : text.toLowerCase(Locale.ROOT).split(" ")) {
            if (word.isEmpty()) {
                continue;
            }
            if (!out.isEmpty()) {
                out.append(' ');
            }
            out.append(Character.toUpperCase(word.charAt(0))).append(word.substring(1));
        }
        return out.toString();
    }

    private static String capitalise(String text) {
        return Character.toUpperCase(text.charAt(0)) + text.substring(1);
    }
}
