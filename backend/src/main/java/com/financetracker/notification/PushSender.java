package com.financetracker.notification;

/** Sends one notification to one app installation. Never throws: the result says what happened. */
public interface PushSender {

    enum Delivery {
        /** Accepted by Firebase Cloud Messaging. */
        DELIVERED,
        /** The device token is no longer valid (app uninstalled, data cleared): forget it. */
        GONE,
        /** Anything else (service down, rate limited, bad credentials): try again next time. */
        FAILED
    }

    Delivery send(String deviceToken, PushMessage message);

    /** False when the server has no Firebase credentials: the app runs and sends nothing. */
    boolean enabled();
}
