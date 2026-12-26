package com.financetracker.account;

import java.time.Clock;
import java.time.Duration;
import java.time.OffsetDateTime;
import java.time.temporal.ChronoUnit;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.auth.RefreshTokenRepository;
import com.financetracker.ratelimit.AuthRateLimits;
import com.financetracker.user.User;
import com.financetracker.user.UserRepository;

import jakarta.servlet.http.HttpServletRequest;

@Service
public class AccountService {

    // Long enough to change your mind, short enough that "delete" means it.
    public static final Duration GRACE_PERIOD = Duration.ofDays(7);

    public record DeletionScheduled(OffsetDateTime deleteAfter) {
    }

    // What a reset deletes, children first: expenses and recurring payments point at categories.
    // The account itself, the name, sessions, devices and notification settings stay.
    private static final String[] RESET_TABLES = {
        "expenses", "recurring_expenses", "categories", "cycles", "notification_log", "cycle_summaries",
        "recurring_suggestion_dismissals", "saving_goals", "friend_payments", "friends", "account_balances",
        "accounts",
    };

    private final UserRepository users;
    private final RefreshTokenRepository refreshTokens;
    private final PasswordEncoder passwordEncoder;
    private final AuthRateLimits rateLimits;
    private final JdbcTemplate jdbc;
    private final Clock clock;

    public AccountService(
            UserRepository users,
            RefreshTokenRepository refreshTokens,
            PasswordEncoder passwordEncoder,
            AuthRateLimits rateLimits,
            JdbcTemplate jdbc,
            Clock clock) {
        this.users = users;
        this.refreshTokens = refreshTokens;
        this.passwordEncoder = passwordEncoder;
        this.rateLimits = rateLimits;
        this.jdbc = jdbc;
        this.clock = clock;
    }

    // The password proves it is the owner, not someone holding an unlocked, signed-in phone.
    // Every session ends at once; the data stays for the grace period, and logging in before
    // it ends keeps the account (see AuthController.login).
    @Transactional
    public DeletionScheduled requestDeletion(UUID userId, String password, HttpServletRequest request) {
        User user = users.findById(userId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Unauthorized"));
        checkPassword(user, password, request);

        OffsetDateTime deleteAfter = OffsetDateTime.now(clock).plus(GRACE_PERIOD).truncatedTo(ChronoUnit.SECONDS);
        user.scheduleDeletion(deleteAfter);
        users.saveAndFlush(user);
        refreshTokens.revokeAllByUserId(userId);
        return new DeletionScheduled(deleteAfter);
    }

    // Starts over without deleting the account: every expense, category, cycle and recurring
    // payment goes, and the next screen is setup again. The password is asked for the same
    // reason as for deletion. The user row is locked first, so a cycle roll-forward or onboarding
    // running at the same moment waits and then sees the reset, never half of it.
    @Transactional
    public void resetData(UUID userId, String password, HttpServletRequest request) {
        User user = users.findByIdForUpdate(userId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Unauthorized"));
        checkPassword(user, password, request);

        for (String table : RESET_TABLES) {
            jdbc.update("DELETE FROM " + table + " WHERE user_id = ?", userId);
        }
        jdbc.update("UPDATE users SET pay_day = NULL, pending_pay_day = NULL, pending_pay_day_from = NULL,"
                + " opening_balance_paise = NULL WHERE id = ?", userId);
    }

    private void checkPassword(User user, String password, HttpServletRequest request) {
        // Same limits as login, so this cannot be used to guess the password.
        rateLimits.checkLogin(request, user.getEmail());
        if (password == null || !passwordEncoder.matches(password, user.getPasswordHash())) {
            // 400, not 401: a 401 would make the app treat the session as ended.
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Password is incorrect");
        }
    }
}
