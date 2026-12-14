package com.financetracker.auth;

import java.time.Clock;
import java.time.OffsetDateTime;
import java.util.UUID;

import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.ratelimit.AuthRateLimits;
import com.financetracker.user.DisplayNames;
import com.financetracker.user.User;
import com.financetracker.user.UserRepository;

import jakarta.servlet.http.HttpServletRequest;

/**
 * Registration and password login, shared by the website (refresh token in a cookie) and the
 * Android app (refresh token in the response body). The controllers only decide how the
 * tokens travel.
 */
@Service
public class AuthService {

    /** Who logged in, and whether this login cancelled a scheduled account deletion. */
    public record LoggedIn(UUID userId, boolean accountRestored) {
    }

    private final UserRepository users;
    private final PasswordEncoder passwordEncoder;
    private final AuthRateLimits rateLimits;
    private final Clock clock;
    // Used for unknown emails so login takes about as long whether or not the email exists.
    private final String dummyHash;

    public AuthService(UserRepository users, PasswordEncoder passwordEncoder, AuthRateLimits rateLimits, Clock clock) {
        this.users = users;
        this.passwordEncoder = passwordEncoder;
        this.rateLimits = rateLimits;
        this.clock = clock;
        this.dummyHash = passwordEncoder.encode("not-a-real-password");
    }

    /** Creates the account and returns its id. 409 if the email is already registered. */
    public UUID register(RegisterRequest request, HttpServletRequest httpRequest) {
        rateLimits.checkRegister(httpRequest);
        String name = DisplayNames.normalize(request.name());
        if (users.existsByEmail(request.email())) {
            throw emailTaken();
        }
        try {
            // Flush now so a simultaneous duplicate registration fails here, not after the response.
            User created = new User(request.email(), passwordEncoder.encode(request.password()));
            created.setDisplayName(name);
            return users.saveAndFlush(created).getId();
        } catch (DataIntegrityViolationException e) {
            throw emailTaken();
        }
    }

    /** Checks the password. The same 401 for an unknown email and a wrong password. */
    public LoggedIn login(LoginRequest request, HttpServletRequest httpRequest) {
        // Before the password check, so a blocked attempt costs no BCrypt work.
        rateLimits.checkLogin(httpRequest, request.email());
        User user = users.findByEmail(request.email()).orElse(null);
        String hash = user != null ? user.getPasswordHash() : dummyHash;
        boolean passwordMatches = passwordEncoder.matches(request.password(), hash);

        if (user == null || !passwordMatches) {
            throw invalidLogin();
        }

        // An account past its deletion time is gone, even if the hourly job has not run yet
        // (the free server sleeps). Before that time, logging in keeps the account.
        boolean restored = false;
        if (user.getDeletionScheduledAt() != null) {
            if (!user.getDeletionScheduledAt().isAfter(OffsetDateTime.now(clock))) {
                users.deleteScheduledUpTo(OffsetDateTime.now(clock));
                throw invalidLogin();
            }
            restored = users.cancelDeletion(user.getId()) == 1;
        }
        return new LoggedIn(user.getId(), restored);
    }

    private static ResponseStatusException invalidLogin() {
        return new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid email or password");
    }

    private static ResponseStatusException emailTaken() {
        return new ResponseStatusException(HttpStatus.CONFLICT, "Unable to register with these details");
    }
}
