package com.financetracker.notification;

import java.time.Clock;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import tools.jackson.databind.json.JsonMapper;

@Configuration
public class NotificationConfig {

    // Without the service account the app runs and simply sends no notifications. One that is
    // set but unusable stops the app at startup, like a missing JWT_SECRET, instead of failing
    // every notification later.
    @Bean
    PushSender pushSender(JsonMapper jsonMapper, Clock clock,
            @Value("${app.push.fcm-service-account}") String serviceAccount) {
        if (serviceAccount.isBlank()) {
            return new DisabledPushSender();
        }
        return new FcmSender(FcmServiceAccount.parse(serviceAccount, jsonMapper), jsonMapper, clock);
    }
}
