package com.financetracker.notification;

import java.time.OffsetDateTime;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

// One app installation that allowed notifications. Written only by PushDeviceRepository's
// native upsert; read to send.
@Entity
@Table(name = "push_devices")
public class PushDevice {

    @Id
    private UUID id;

    @Column(name = "user_id", nullable = false)
    private UUID userId;

    // The FCM registration token. Secret-ish: it lets anyone with server credentials reach the phone.
    @Column(nullable = false)
    private String token;

    @Column(name = "registered_at", nullable = false, insertable = false, updatable = false)
    private OffsetDateTime registeredAt;

    protected PushDevice() {
        // required by JPA
    }

    public UUID getId() {
        return id;
    }

    public UUID getUserId() {
        return userId;
    }

    public String getToken() {
        return token;
    }

    public OffsetDateTime getRegisteredAt() {
        return registeredAt;
    }
}
