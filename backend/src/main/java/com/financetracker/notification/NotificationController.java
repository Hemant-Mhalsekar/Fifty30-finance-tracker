package com.financetracker.notification;

import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;

@Tag(name = "Notifications")
@RestController
@RequestMapping("/api/notifications")
public class NotificationController {

    // Never logged: the token reaches the phone.
    public record DeviceRequest(String token) {
    }

    public record StatusView(boolean enabled) {
    }

    public record SettingsRequest(Boolean recurringDue, Boolean eveningReminder, Boolean budgetAlerts,
            Boolean cycleSummary, Boolean goalMilestones) {
    }

    private final NotificationService service;

    public NotificationController(NotificationService service) {
        this.service = service;
    }

    @Operation(summary = "Whether this server sends notifications",
            description = "False when it has no Firebase credentials; the app then hides its notification switch.")
    @GetMapping("/status")
    public StatusView status() {
        return new StatusView(service.enabled());
    }

    @Operation(summary = "Turn notifications on for this phone",
            description = "Send the app's FCM registration token. Sending a known token again moves it to you;"
                    + " up to 10 devices are kept, newest first. Send it again whenever FCM gives the app a new one.")
    @PostMapping("/devices")
    public ResponseEntity<Void> registerDevice(@AuthenticationPrincipal Jwt jwt, @RequestBody DeviceRequest request) {
        service.registerDevice(userId(jwt), request.token());
        return ResponseEntity.noContent().build();
    }

    @Operation(summary = "Turn notifications off for this phone",
            description = "Removes your device with this token (call it before logging out); an unknown token is"
                    + " not an error.")
    @PostMapping("/devices/remove")
    public ResponseEntity<Void> removeDevice(@AuthenticationPrincipal Jwt jwt, @RequestBody DeviceRequest request) {
        service.removeDevice(userId(jwt), request.token());
        return ResponseEntity.noContent().build();
    }

    @Operation(summary = "Send a test notification", description = "To every device of yours; 5 per 10 minutes.")
    @PostMapping("/test")
    public ResponseEntity<NotificationService.SendResult> test(@AuthenticationPrincipal Jwt jwt) {
        return ResponseEntity.status(HttpStatus.ACCEPTED).body(service.sendTest(userId(jwt)));
    }

    @Operation(summary = "Which notifications you get", description = "All on until you change them.")
    @GetMapping("/settings")
    public NotificationSettings settings(@AuthenticationPrincipal Jwt jwt) {
        return service.settings(userId(jwt));
    }

    @Operation(summary = "Choose which notifications you get",
            description = "The first four values are required; goalMilestones stays as it is when left out.")
    @PutMapping("/settings")
    public NotificationSettings updateSettings(@AuthenticationPrincipal Jwt jwt,
            @RequestBody SettingsRequest request) {
        return service.updateSettings(userId(jwt), request.recurringDue(), request.eveningReminder(),
                request.budgetAlerts(), request.cycleSummary(), request.goalMilestones());
    }

    private static UUID userId(Jwt jwt) {
        return UUID.fromString(jwt.getSubject());
    }
}
