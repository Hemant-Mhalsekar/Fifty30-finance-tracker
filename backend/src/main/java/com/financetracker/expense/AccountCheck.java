package com.financetracker.expense;

import java.util.UUID;

/** Whether an account (net worth, V26) belongs to the user, so an expense can come out of it. */
@FunctionalInterface
public interface AccountCheck {

    boolean owns(UUID userId, UUID accountId);
}
