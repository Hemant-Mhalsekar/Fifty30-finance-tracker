package com.financetracker.category;

import java.util.UUID;

import com.financetracker.common.BudgetType;

// type is null for the protected Other category. emoji is null until the person picks one, and
// limitPaise (a limit per pay cycle) until one is set.
public record CategoryView(UUID id, String name, BudgetType type, boolean archived, String emoji, Long limitPaise) {

    public static CategoryView from(Category category) {
        return new CategoryView(
                category.getId(),
                category.getName(),
                category.getType(),
                category.isArchived(),
                category.getEmoji(),
                category.getLimitPaise());
    }
}

