package com.financetracker.smartadd;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.LocalDate;
import java.util.List;

import org.junit.jupiter.api.Test;

import com.financetracker.expense.PaymentMethod;
import com.financetracker.smartadd.PaymentTextParser.Item;
import com.financetracker.smartadd.PaymentTextParser.Kind;
import com.financetracker.smartadd.PaymentTextParser.Result;

class PaymentTextParserTest {

    private static final LocalDate TODAY = LocalDate.of(2026, 12, 22);

    private static Item one(String text) {
        Result result = PaymentTextParser.parse(text, TODAY);
        assertEquals(Kind.EXPENSES, result.kind(), text);
        assertEquals(1, result.items().size(), text);
        return result.items().getFirst();
    }

    @Test
    void readsBankUpiAndCardMessages() {
        assertEquals(new Item(45_000, "Zomato", LocalDate.of(2026, 12, 21)),
                one("Rs.450.00 debited from A/c XX1234 on 21-12-26 to VPA zomato@hdfcbank. Ref no 635123456789."
                        + " Not you? Call 18002586161"));
        assertEquals(new Item(125_000, "Swiggy", LocalDate.of(2026, 12, 20)),
                one("Dear Customer, Rs 1,250.00 is debited from your a/c XXXX9012 for UPI txn to SWIGGY on"
                        + " 20/12/2026. UPI Ref 123456789012"));
        assertEquals(new Item(19_900, "Netflix", LocalDate.of(2026, 12, 21)),
                one("Sent Rs.199.00 From HDFC Bank A/C x1234 To NETFLIX On 21/12/26 Ref 634512345678 Not You?"));
        // The first amount is the payment, not the available limit after it.
        assertEquals(new Item(23_000, "Uber India", LocalDate.of(2026, 12, 21)),
                one("INR 230.00 spent on ICICI Bank Card XX5678 on 21-Dec-26 at UBER INDIA. Avl Lmt: INR 1,20,000.00"));
        // UPI apps' own notifications.
        assertEquals(new Item(45_000, "Zomato", TODAY), one("₹450 paid to Zomato"));
        assertEquals(new Item(23_000, "Uber", TODAY), one("Paid ₹230 to Uber"));
        // A QR handle keeps the shop's name; a phone-number handle has no name to keep.
        assertEquals("Paytm", one("Rs 120 debited to VPA paytmqr2810050501@paytm on 22-12-26").description());
        assertEquals("UPI payment", one("Rs 300 debited from A/c XX1 to VPA 9876543210@ybl on 22-12-26").description());
    }

    @Test
    void creditsOtpsAndOtherMessagesAreNotExpenses() {
        assertEquals(Kind.CREDIT,
                PaymentTextParser.parse("Rs.50,000.00 credited to A/c XX1234 on 01-12-26 by NEFT SALARY", TODAY).kind());
        assertEquals(Kind.CREDIT, PaymentTextParser.parse("Refund of Rs 499 received for your order", TODAY).kind());
        assertEquals(Kind.NOT_A_PAYMENT,
                PaymentTextParser.parse("123456 is your OTP for a txn of Rs 450 at Zomato. Do not share.", TODAY).kind());
        assertEquals(Kind.UNREADABLE, PaymentTextParser.parse("Lunch with the team", TODAY).kind());
    }

    @Test
    void dropsTheTalkAroundASpokenLine() {
        Result result = PaymentTextParser.parse("okay so I paid for chai that was 250", TODAY);
        assertEquals(List.of(new Item(25_000, "Chai", TODAY)), result.items());
        Result spoken = PaymentTextParser.parse("I spent on the auto it was about 120 rupees, chai and samosa 60", TODAY);
        assertEquals(List.of(new Item(12_000, "Auto", TODAY), new Item(6_000, "Chai and samosa", TODAY)),
                spoken.items());
        assertEquals(List.of(new Item(84_000, "Movie", TODAY)),
                PaymentTextParser.parse("added 840 for movie", TODAY).items());
        assertEquals(List.of(new Item(30_000, "Petrol", TODAY)),
                PaymentTextParser.parse("log 300 for petrol", TODAY).items());
    }

    @Test
    void readsQuickLines() {
        Result result = PaymentTextParser.parse("chai 40, uber 230 yesterday\n2 samosas 30", TODAY);
        assertEquals(Kind.EXPENSES, result.kind());
        assertEquals(List.of(
                new Item(4_000, "Chai", TODAY),
                new Item(23_000, "Uber", TODAY.minusDays(1)),
                new Item(3_000, "2 samosas", TODAY)), result.items());
        assertEquals(new Item(50_050, "Groceries", TODAY), one("paid 500.50 for groceries"));
        assertEquals(new Item(4_000, "Chai", TODAY), one("rs 40 chai"));
    }

    @Test
    void misreadDatesAndAmountsAreSafe() {
        // A date in the future or long ago is taken as today.
        assertEquals(TODAY, one("Rs 100 debited from A/c XX1 on 30-12-26 to VPA shop@upi").date());
        assertEquals(TODAY, one("Rs 100 debited from A/c XX1 on 01-01-20 to VPA shop@upi").date());
        // "21 Dec" seen in January is last December.
        assertEquals(LocalDate.of(2026, 12, 21),
                PaymentTextParser.parse("Rs 100 spent on Card XX1 on 21 Dec at Cafe.", LocalDate.of(2027, 1, 2))
                        .items().getFirst().date());
        assertTrue(PaymentTextParser.toPaise("0").isEmpty());
        assertTrue(PaymentTextParser.toPaise("99999999999").isEmpty());
        assertEquals(PaymentTextParser.MAX_ITEMS,
                PaymentTextParser.parse("a 1, b 2, c 3, d 4, e 5, f 6, g 7, h 8, i 9, j 10, k 11", TODAY).items().size());
    }

    @Test
    void spokenAmountsMayHaveSwallowedAForOrATo() {
        // The 4 or 2 is offered as 0 only when a word follows the amount straight away.
        assertEquals(25_000L, PaymentTextParser.misheardAlternative("254", " groceries"));
        assertEquals(50_000L, PaymentTextParser.misheardAlternative("502", " Rahul"));
        assertEquals(4_000L, PaymentTextParser.misheardAlternative("44", " chai"));
        assertEquals(null, PaymentTextParser.misheardAlternative("254", " for groceries"));
        assertEquals(null, PaymentTextParser.misheardAlternative("254", " rupees"));
        assertEquals(null, PaymentTextParser.misheardAlternative("254", ""));
        assertEquals(null, PaymentTextParser.misheardAlternative("250", " groceries"));
        assertEquals(null, PaymentTextParser.misheardAlternative("4", " groceries"));
        assertEquals(null, PaymentTextParser.misheardAlternative("254.50", " groceries"));

        Item item = PaymentTextParser.parse("I paid 254 groceries", TODAY, true).items().getFirst();
        assertEquals(new Item(25_400, "Groceries", TODAY, 25_000L), item);
        assertEquals(new Item(25_400, "Groceries", TODAY),
                PaymentTextParser.parse("I paid 254 groceries", TODAY).items().getFirst());
    }

    @Test
    void addsUpSumsAndSplitsOnAndWhenEachSideHasAnAmount() {
        // People say "spent Rs ..." too: without a bank's words it's a line, not a message.
        assertEquals(List.of(new Item(35_000, "Burger King", TODAY)),
                PaymentTextParser.parse("I spent, I spent Rs 100 + 250 on Burger King", TODAY).items());
        assertEquals(List.of(new Item(4_000, "Chai", TODAY), new Item(3_000, "Samosa", TODAY)),
                PaymentTextParser.parse("chai 40 and samosa 30", TODAY).items());
        assertEquals(List.of(new Item(6_000, "Chai and samosa", TODAY)),
                PaymentTextParser.parse("chai and samosa 60", TODAY).items());
        assertEquals("Rs 350.5 on lunch", PaymentTextParser.addUp("Rs 100 + ₹250.50 on lunch"));
    }

    @Test
    void readsHowAPaymentWasMadeOnlyWhenTheTextSays() {
        assertEquals(PaymentMethod.UPI, PaymentTextParser.paymentMethod(
                "Rs 450 debited from A/c XX1234 to VPA zomato@okaxis via UPI"));
        assertEquals(PaymentMethod.UPI, PaymentTextParser.paymentMethod("Paid ₹230 to Uber"));
        assertEquals(PaymentMethod.UPI, PaymentTextParser.paymentMethod("Rs 899 paid using PhonePe"));
        assertEquals(PaymentMethod.CARD, PaymentTextParser.paymentMethod(
                "INR 1,299 spent on your HDFC Credit Card ending 4321 at AMAZON"));
        assertEquals(PaymentMethod.CARD, PaymentTextParser.paymentMethod("Rs.120 debited on Card XX9876 at STARBUCKS"));
        assertEquals(PaymentMethod.BANK, PaymentTextParser.paymentMethod("Rs 5000 transferred via NEFT to Ramesh"));
        assertEquals(PaymentMethod.CASH, PaymentTextParser.paymentMethod("250 cash for groceries"));
        assertNull(PaymentTextParser.paymentMethod("Coffee 120"));
    }
}
