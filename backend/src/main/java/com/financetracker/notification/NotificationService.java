package com.financetracker.notification;

import java.time.Duration;
import java.util.List;
import java.util.UUID;
import java.util.regex.Pattern;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.ratelimit.RateLimiter;

/**
 * App installations that get notifications, per-person notification settings, and sending.
 * Sending never throws and never holds a transaction open while it waits on FCM.
 */
@Service
public class NotificationService {

    static final int MAX_DEVICES = 10;

    // FCM registration tokens are long strings of these characters; anything else is junk.
    private static final Pattern DEVICE_TOKEN = Pattern.compile("[A-Za-z0-9_:-]{20,4096}");

    public record SendResult(int devices, int delivered) {
    }

    private final PushDeviceRepository devices;
    private final NotificationSettingsRepository settings;
    private final PushSender sender;
    private final RateLimiter rateLimiter;
    private final TransactionTemplate transaction;

    public NotificationService(PushDeviceRepository devices, NotificationSettingsRepository settings,
            PushSender sender, RateLimiter rateLimiter, PlatformTransactionManager transactionManager) {
        this.devices = devices;
        this.settings = settings;
        this.sender = sender;
        this.rateLimiter = rateLimiter;
        this.transaction = new TransactionTemplate(transactionManager);
    }

    /** Whether this server can send at all (it has Firebase credentials). */
    public boolean enabled() {
        return sender.enabled();
    }

    @Transactional
    public void registerDevice(UUID userId, String token) {
        requireEnabled();
        String checked = checkToken(token);
        if (devices.upsert(userId, checked) == 0) {
            // The account was deleted while the access token was still valid.
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Unauthorized");
        }
        devices.keepNewest(userId, MAX_DEVICES);
    }

    // Only removes this user's own row; an unknown token is already "off", so no error.
    @Transactional
    public void removeDevice(UUID userId, String token) {
        devices.deleteByTokenAndUser(checkToken(token), userId);
    }

    @Transactional(readOnly = true)
    public NotificationSettings settings(UUID userId) {
        return settings.find(userId).orElse(NotificationSettings.ALL_ON);
    }

    @Transactional
    public NotificationSettings updateSettings(UUID userId, Boolean recurringDue, Boolean eveningReminder,
            Boolean budgetAlerts, Boolean cycleSummary) {
        return updateSettings(userId, recurringDue, eveningReminder, budgetAlerts, cycleSummary, null);
    }

    /** goalMilestones may be left out (an older app doesn't know it): it then stays as it is. */
    @Transactional
    public NotificationSettings updateSettings(UUID userId, Boolean recurringDue, Boolean eveningReminder,
            Boolean budgetAlerts, Boolean cycleSummary, Boolean goalMilestones) {
        if (recurringDue == null || eveningReminder == null || budgetAlerts == null || cycleSummary == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "All four settings are required");
        }
        boolean milestones = goalMilestones != null ? goalMilestones : settings(userId).goalMilestones();
        NotificationSettings next = new NotificationSettings(recurringDue, eveningReminder, budgetAlerts, cycleSummary,
                milestones);
        if (settings.save(userId, next) == 0) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Unauthorized");
        }
        return next;
    }

    /** "Send a test" in Settings: every device of this person, right away. */
    public SendResult sendTest(UUID userId) {
        requireEnabled();
        rateLimiter.consume("push-test", userId.toString(), 5, Duration.ofMinutes(10));
        if (devices.countByUserId(userId) == 0) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Turn on notifications on a device first");
        }
        return sendToUser(userId, new PushMessage("Notifications are on",
                "Fifty30 will remind you here. You can choose which ones in Settings.", "/settings", "test", 60,
                PushMessage.Urgency.NORMAL));
    }

    /**
     * Sends to every device of the person and forgets devices the push service no longer knows.
     * Returns how many accepted it; failures are logged by the sender, never thrown.
     */
    public SendResult sendToUser(UUID userId, PushMessage message) {
        List<PushDevice> found = devices.findAllByUserId(userId);
        int delivered = 0;
        for (PushDevice device : found) {
            PushSender.Delivery result;
            try {
                result = sender.send(device.getToken(), message);
            } catch (RuntimeException e) {
                // A bug or a signing failure: one device never stops the others.
                result = PushSender.Delivery.FAILED;
            }
            if (result == PushSender.Delivery.DELIVERED) {
                delivered++;
            } else if (result == PushSender.Delivery.GONE) {
                transaction.executeWithoutResult(status -> devices.deleteGone(device.getToken()));
            }
        }
        return new SendResult(found.size(), delivered);
    }

    private void requireEnabled() {
        if (!sender.enabled()) {
            // 409 rather than 503: the server is fine, this feature is just not configured.
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Notifications are not set up on this server");
        }
    }

    static String checkToken(String token) {
        if (token == null || token.isBlank()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Device token is required");
        }
        String trimmed = token.trim();
        if (!DEVICE_TOKEN.matcher(trimmed).matches()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid device token");
        }
        return trimmed;
    }
}
