package com.financetracker.notification;

import java.util.regex.Pattern;

/**
 * One notification. The phone shows title and body; the app opens url (an app path such as
 * "/recurring") when it is tapped. A newer notification with the same tag replaces an older one
 * instead of stacking. ttlSeconds is how long FCM keeps it for a phone that is offline; urgency
 * HIGH wakes the phone at once, the others may wait for a convenient moment.
 */
public record PushMessage(String title, String body, String url, String tag, int ttlSeconds, Urgency urgency) {

    public enum Urgency {
        LOW, NORMAL, HIGH
    }

    // Short and plain, so it works as an Android notification tag and an FCM collapse key.
    private static final Pattern TOPIC = Pattern.compile("[A-Za-z0-9_-]{1,32}");

    public PushMessage {
        if (title == null || title.isBlank() || title.length() > 100) {
            throw new IllegalArgumentException("Title must be 1 to 100 characters");
        }
        if (body == null || body.length() > 300) {
            throw new IllegalArgumentException("Body must be at most 300 characters");
        }
        if (url == null || !url.startsWith("/") || url.startsWith("//")) {
            throw new IllegalArgumentException("URL must be a path inside the app");
        }
        if (tag != null && !TOPIC.matcher(tag).matches()) {
            throw new IllegalArgumentException("Tag must be 1 to 32 letters, digits, - or _");
        }
        if (ttlSeconds < 0 || ttlSeconds > 7 * 24 * 60 * 60) {
            throw new IllegalArgumentException("TTL must be between 0 seconds and 7 days");
        }
        if (urgency == null) {
            throw new IllegalArgumentException("Urgency is required");
        }
    }
}
