package com.financetracker.notification;

// Used when FIREBASE_SERVICE_ACCOUNT is not set: the app runs, notifications are simply unavailable.
public class DisabledPushSender implements PushSender {

    @Override
    public Delivery send(String deviceToken, PushMessage message) {
        return Delivery.FAILED;
    }

    @Override
    public boolean enabled() {
        return false;
    }
}
