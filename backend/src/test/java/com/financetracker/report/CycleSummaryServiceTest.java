package com.financetracker.report;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import java.util.Optional;

import org.junit.jupiter.api.Test;

// The AI only words the summary: an answer with a number that isn't in the facts is thrown away.
class CycleSummaryServiceTest {

    private static final List<String> FACTS = List.of(
            "Saved ₹12,000 of the ₹85,000 income (14%).",
            "Wants: ₹27,100 spent, ₹1,600 over the ₹25,500 plan.",
            "Top places and items: Swiggy ₹2,100 (6 times).");

    @Test
    void keepsLinesWhoseNumbersAreAllInTheFacts() {
        Optional<List<String>> lines = CycleSummaryService.checked("""
                - You saved ₹12,000 this cycle, 14% of what came in.
                2. Wants went ₹1,600 over plan, with Swiggy at ₹2,100 across 6 orders.
                "Keep an eye on weekend orders next cycle."
                """, FACTS);
        assertEquals(List.of(
                "You saved ₹12,000 this cycle, 14% of what came in.",
                "Wants went ₹1,600 over plan, with Swiggy at ₹2,100 across 6 orders.",
                "Keep an eye on weekend orders next cycle."), lines.orElseThrow());
    }

    @Test
    void throwsAwayAnAnswerWithAMadeUpNumberOrTooFewLines() {
        assertTrue(CycleSummaryService.checked("You saved ₹12,500.\nWants went over plan.", FACTS).isEmpty());
        assertTrue(CycleSummaryService.checked("You saved 15% this time.\nWants went over plan.", FACTS).isEmpty());
        assertTrue(CycleSummaryService.checked("Saved ₹12,000.", FACTS).isEmpty());
        assertTrue(CycleSummaryService.checked("x".repeat(200) + "\nWants went over plan.", FACTS).isEmpty());
    }

    @Test
    void theHashChangesWithTheFacts() {
        assertEquals(CycleSummaryService.hash(FACTS), CycleSummaryService.hash(List.copyOf(FACTS)));
        assertTrue(!CycleSummaryService.hash(FACTS).equals(CycleSummaryService.hash(FACTS.subList(0, 2))));
        assertEquals(32, CycleSummaryService.hash(FACTS).length());
    }
}
