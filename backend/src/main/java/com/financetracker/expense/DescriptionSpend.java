package com.financetracker.expense;

// Spending at one payee or on one item in a date range (descriptions compared without case),
// for the cycle summary's "mostly Swiggy".
public record DescriptionSpend(String description, long spentPaise, long expenseCount) {
}
