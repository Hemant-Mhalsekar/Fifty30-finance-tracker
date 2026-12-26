package com.financetracker.smartadd;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;

/**
 * Common Indian merchants and words, mapped to the default category names. Used when the user has
 * never logged this description before; their own history always wins.
 */
public final class MerchantCategories {

    private static final Map<String, List<String>> WORDS = new LinkedHashMap<>();

    static {
        WORDS.put("Dining", List.of("zomato", "swiggy", "dominos", "domino's", "pizza", "mcdonald", "kfc", "burger",
                "starbucks", "cafe", "coffee", "chai", "tea", "restaurant", "dinner", "lunch", "breakfast", "biryani",
                "snacks", "samosa", "eatclub", "barbeque"));
        WORDS.put("Groceries", List.of("bigbasket", "blinkit", "zepto", "instamart", "dmart", "jiomart", "grocer",
                "groceries", "vegetables", "fruit", "milk", "kirana", "supermarket", "more retail", "reliance fresh"));
        WORDS.put("Transport", List.of("uber", "ola", "rapido", "metro", "irctc", "railway", "bus", "auto", "cab",
                "petrol", "fuel", "diesel", "fastag", "parking", "redbus", "indian oil", "hpcl", "bpcl"));
        WORDS.put("Utilities and Bills", List.of("electricity", "bescom", "tata power", "adani", "water bill", "gas",
                "airtel", "jio", "vodafone", "vi ", "broadband", "wifi", "internet", "recharge", "mobile bill", "dth"));
        WORDS.put("Subscriptions", List.of("netflix", "spotify", "hotstar", "prime video", "youtube premium",
                "apple.com", "google one", "icloud", "sonyliv", "zee5", "chatgpt", "openai"));
        WORDS.put("Shopping", List.of("amazon", "flipkart", "myntra", "ajio", "meesho", "nykaa", "decathlon",
                "croma", "reliance digital", "shoes", "clothes", "shirt"));
        WORDS.put("Entertainment", List.of("bookmyshow", "pvr", "inox", "movie", "cinema", "concert", "game"));
        WORDS.put("Health", List.of("apollo", "pharmeasy", "1mg", "netmeds", "pharmacy", "medical", "medicine",
                "hospital", "clinic", "doctor", "lab test", "practo", "gym", "cult"));
        WORDS.put("Rent", List.of("rent", "landlord", "nobroker", "pg "));
        WORDS.put("EMI and Loans", List.of("emi", "loan", "bajaj finserv", "home credit"));
        WORDS.put("Investments", List.of("zerodha", "groww", "upstox", "sip", "mutual fund", "kuvera", "coin by",
                "ppf", "nps", "smallcase"));
        WORDS.put("Courses and Learning", List.of("udemy", "coursera", "unacademy", "byju", "course", "books",
                "leetcode"));
    }

    private MerchantCategories() {
    }

    /** The default category name for a description, if a known word is in it. */
    public static Optional<String> guess(String description) {
        String text = " " + description.toLowerCase(Locale.ROOT) + " ";
        for (Map.Entry<String, List<String>> entry : WORDS.entrySet()) {
            for (String word : entry.getValue()) {
                if (matches(text, word)) {
                    return Optional.of(entry.getKey());
                }
            }
        }
        return Optional.empty();
    }

    // Whole words only, so "ola" does not match "cola" and "tea" does not match "steam".
    private static boolean matches(String text, String word) {
        String w = word.strip();
        int at = text.indexOf(w);
        while (at >= 0) {
            boolean startOk = !Character.isLetterOrDigit(text.charAt(at - 1));
            int end = at + w.length();
            boolean endOk = end >= text.length() || !Character.isLetterOrDigit(text.charAt(end));
            if (startOk && endOk) {
                return true;
            }
            at = text.indexOf(w, at + 1);
        }
        return false;
    }
}
