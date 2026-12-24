package com.financetracker.expense;

/** How an expense was paid; optional on every expense. BANK is a bank transfer (NEFT, IMPS, net banking). */
public enum PaymentMethod {
    UPI, CARD, CASH, BANK
}
