package com.financetracker.notification;

import java.io.IOException;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * Sends notifications through the Firebase Cloud Messaging HTTP v1 API with the JDK HttpClient,
 * no Google library. The service account's signed JWT is swapped for an OAuth access token,
 * which is kept until 5 minutes before it expires; a 401 from FCM gets one fresh token and
 * one retry.
 */
public class FcmSender implements PushSender {

    private static final Logger log = LoggerFactory.getLogger(FcmSender.class);

    // Android shows notifications in this channel; the app creates it on first start.
    static final String CHANNEL_ID = "reminders";

    private final HttpClient http;
    private final FcmServiceAccount account;
    private final URI sendUri;
    private final JsonMapper json;
    private final Clock clock;

    // Guarded by this.
    private String accessToken;
    private Instant accessTokenRenewAt = Instant.MIN;

    public FcmSender(FcmServiceAccount account, JsonMapper json, Clock clock) {
        this(HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(10)).build(), account,
                URI.create("https://fcm.googleapis.com/v1/projects/" + account.projectId() + "/messages:send"),
                json, clock);
    }

    FcmSender(HttpClient http, FcmServiceAccount account, URI sendUri, JsonMapper json, Clock clock) {
        this.http = http;
        this.account = account;
        this.sendUri = sendUri;
        this.json = json;
        this.clock = clock;
    }

    @Override
    public boolean enabled() {
        return true;
    }

    @Override
    public Delivery send(String deviceToken, PushMessage message) {
        String body = json.writeValueAsString(Map.of("message", message(deviceToken, message)));
        try {
            HttpResponse<String> response = post(body, accessToken(false));
            if (response.statusCode() == 401) {
                // The cached access token was revoked or expired early: one fresh one, one retry.
                response = post(body, accessToken(true));
            }
            return delivery(response);
        } catch (IOException e) {
            log.warn("FCM send failed: {}", e.getClass().getSimpleName());
            return Delivery.FAILED;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return Delivery.FAILED;
        }
    }

    private HttpResponse<String> post(String body, String bearer) throws IOException, InterruptedException {
        HttpRequest request = HttpRequest.newBuilder(sendUri)
                .timeout(Duration.ofSeconds(15))
                .header("Authorization", "Bearer " + bearer)
                .header("Content-Type", "application/json; charset=UTF-8")
                .POST(HttpRequest.BodyPublishers.ofString(body, StandardCharsets.UTF_8))
                .build();
        return http.send(request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
    }

    private static Delivery delivery(HttpResponse<String> response) {
        int status = response.statusCode();
        if (status / 100 == 2) {
            return Delivery.DELIVERED;
        }
        String error = response.body() == null ? "" : response.body();
        // UNREGISTERED (404): the app was uninstalled or its token replaced. A 400 about the
        // registration token: the stored token was never valid. Either way, forget the device.
        if (status == 404 || error.contains("\"UNREGISTERED\"")
                || (status == 400 && error.contains("registration token"))) {
            return Delivery.GONE;
        }
        // Only the status: the body can echo the device token.
        log.warn("FCM returned HTTP {}", status);
        return Delivery.FAILED;
    }

    /** The FCM HTTP v1 message: shown by Android itself, with the app path as data. */
    private static Map<String, Object> message(String deviceToken, PushMessage message) {
        Map<String, Object> notification = new LinkedHashMap<>();
        notification.put("title", message.title());
        notification.put("body", message.body());

        Map<String, Object> data = new LinkedHashMap<>();
        data.put("url", message.url());

        Map<String, Object> androidNotification = new LinkedHashMap<>();
        androidNotification.put("channel_id", CHANNEL_ID);

        Map<String, Object> android = new LinkedHashMap<>();
        android.put("priority", message.urgency() == PushMessage.Urgency.HIGH ? "HIGH" : "NORMAL");
        android.put("ttl", message.ttlSeconds() + "s");
        if (message.tag() != null) {
            data.put("tag", message.tag());
            // FCM keeps only the newest one per key for an offline phone; Android replaces the
            // shown notification with the same tag.
            android.put("collapse_key", message.tag());
            androidNotification.put("tag", message.tag());
        }
        android.put("notification", androidNotification);

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("token", deviceToken);
        body.put("notification", notification);
        body.put("data", data);
        body.put("android", android);
        return body;
    }

    private synchronized String accessToken(boolean renew) throws IOException, InterruptedException {
        Instant now = clock.instant();
        if (!renew && accessToken != null && now.isBefore(accessTokenRenewAt)) {
            return accessToken;
        }
        String form = "grant_type=" + URLEncoder.encode("urn:ietf:params:oauth:grant-type:jwt-bearer", StandardCharsets.UTF_8)
                + "&assertion=" + URLEncoder.encode(account.signedAssertion(now, json), StandardCharsets.UTF_8);
        HttpRequest request = HttpRequest.newBuilder(account.tokenUri())
                .timeout(Duration.ofSeconds(15))
                .header("Content-Type", "application/x-www-form-urlencoded")
                .POST(HttpRequest.BodyPublishers.ofString(form, StandardCharsets.UTF_8))
                .build();
        HttpResponse<String> response = http.send(request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
        if (response.statusCode() != 200) {
            throw new IOException("Google token endpoint returned HTTP " + response.statusCode());
        }
        String token;
        long expiresIn;
        try {
            JsonNode answer = json.readTree(response.body());
            JsonNode tokenNode = answer.get("access_token");
            JsonNode expiresNode = answer.get("expires_in");
            token = tokenNode == null ? null : tokenNode.asText();
            expiresIn = expiresNode == null ? 3600 : expiresNode.asLong();
        } catch (JacksonException e) {
            throw new IOException("Google token endpoint answered something unreadable");
        }
        if (token == null || token.isBlank()) {
            throw new IOException("Google token endpoint gave no access token");
        }
        accessToken = token;
        // Renew 5 minutes early so a token never expires on the way to FCM.
        accessTokenRenewAt = now.plusSeconds(Math.max(60, expiresIn - 300));
        return accessToken;
    }
}
