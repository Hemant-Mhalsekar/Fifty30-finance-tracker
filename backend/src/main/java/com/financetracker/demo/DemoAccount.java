package com.financetracker.demo;

import java.util.Locale;
import java.util.Optional;
import java.util.UUID;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import com.financetracker.user.User;
import com.financetracker.user.UserRepository;

/**
 * The shared demo account behind "Try the demo": an ordinary account with sample data, named by
 * app.demo.email (DEMO_EMAIL). Empty turns the demo off. Whoever signs in to it, by the demo button
 * or with its password, can only read (DemoReadOnlyInterceptor); to change its data, unset
 * DEMO_EMAIL for a moment.
 */
@Component
public class DemoAccount {

    private final String email;
    private final UserRepository users;

    // Found once; the account's id never changes.
    private volatile UUID userId;

    public DemoAccount(@Value("${app.demo.email:}") String email, UserRepository users) {
        this.email = email == null ? "" : email.trim().toLowerCase(Locale.ROOT);
        this.users = users;
    }

    public boolean isEnabled() {
        return !email.isEmpty();
    }

    /** The demo account's id; empty when the demo is off or the account does not exist. */
    public Optional<UUID> userId() {
        if (!isEnabled()) {
            return Optional.empty();
        }
        UUID id = userId;
        if (id == null) {
            id = users.findByEmail(email).map(User::getId).orElse(null);
            userId = id;
        }
        return Optional.ofNullable(id);
    }

    public boolean isDemo(UUID id) {
        return id != null && isEnabled() && userId().map(id::equals).orElse(false);
    }
}
