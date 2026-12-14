package com.financetracker.notification;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URI;
import java.net.URLDecoder;
import java.net.http.HttpClient;
import java.nio.charset.StandardCharsets;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.Signature;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.Base64;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

// Against a local stand-in for Google's token endpoint and FCM: checks what they would receive.
class FcmSenderTest {

    private static final Instant NOW = Instant.parse("2026-12-14T03:30:00Z");

    private final JsonMapper json = JsonMapper.builder().build();
    private final List<String> tokenRequests = new CopyOnWriteArrayList<>();
    private final List<String> sendAuthorizations = new CopyOnWriteArrayList<>();
    private final AtomicReference<String> sentBody = new AtomicReference<>();
    private final AtomicInteger sendStatus = new AtomicInteger(200);
    private final AtomicReference<String> sendAnswer = new AtomicReference<>("{\"name\":\"projects/p/messages/1\"}");
    private final AtomicInteger issued = new AtomicInteger();
    // FCM answers 401 to the first N sends, as it would to an access token that was revoked.
    private final AtomicInteger unauthorizedSends = new AtomicInteger();

    private HttpServer server;
    private KeyPair keys;
    private FcmSender sender;

    @BeforeEach
    void start() throws Exception {
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        server.createContext("/token", exchange -> {
            tokenRequests.add(new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8));
            answer(exchange, 200, "{\"access_token\":\"access-" + issued.incrementAndGet()
                    + "\",\"expires_in\":3599,\"token_type\":\"Bearer\"}");
        });
        server.createContext("/v1/projects/fifty30-test/messages:send", exchange -> {
            sendAuthorizations.add(exchange.getRequestHeaders().getFirst("Authorization"));
            sentBody.set(new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8));
            if (unauthorizedSends.getAndDecrement() > 0) {
                answer(exchange, 401, "{\"error\":{\"status\":\"UNAUTHENTICATED\"}}");
            } else {
                answer(exchange, sendStatus.get(), sendAnswer.get());
            }
        });
        server.start();

        KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
        generator.initialize(2048);
        keys = generator.generateKeyPair();
        String base = "http://127.0.0.1:" + server.getAddress().getPort();
        FcmServiceAccount account = new FcmServiceAccount("fifty30-test", "sender@fifty30-test.iam.gserviceaccount.com",
                keys.getPrivate(), URI.create(base + "/token"));
        sender = new FcmSender(HttpClient.newHttpClient(), account,
                URI.create(base + "/v1/projects/fifty30-test/messages:send"), json, Clock.fixed(NOW, ZoneOffset.UTC));
    }

    @AfterEach
    void stop() {
        server.stop(0);
    }

    @Test
    void getsAnAccessTokenWithASignedJwtAndSendsAnAndroidNotification() throws Exception {
        PushMessage message = new PushMessage("Rent is due today", "₹15,000. Tap to add it or skip it.", "/recurring",
                "recurring-due", 6 * 3600, PushMessage.Urgency.HIGH);

        assertEquals(PushSender.Delivery.DELIVERED, sender.send("device-token-1", message));

        // The token request is an RFC 7523 JWT bearer grant, signed by the service account's key.
        assertEquals(1, tokenRequests.size());
        String form = tokenRequests.getFirst();
        assertTrue(form.startsWith("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion="), form);
        String jwt = URLDecoder.decode(form.substring(form.indexOf("assertion=") + 10), StandardCharsets.UTF_8);
        String[] parts = jwt.split("\\.");
        assertEquals(3, parts.length);
        Signature verify = Signature.getInstance("SHA256withRSA");
        verify.initVerify(keys.getPublic());
        verify.update((parts[0] + "." + parts[1]).getBytes(StandardCharsets.US_ASCII));
        assertTrue(verify.verify(Base64.getUrlDecoder().decode(parts[2])), "JWT signature must verify");
        JsonNode header = json.readTree(Base64.getUrlDecoder().decode(parts[0]));
        assertEquals("RS256", header.get("alg").asText());
        JsonNode claims = json.readTree(Base64.getUrlDecoder().decode(parts[1]));
        assertEquals("sender@fifty30-test.iam.gserviceaccount.com", claims.get("iss").asText());
        assertEquals("https://www.googleapis.com/auth/firebase.messaging", claims.get("scope").asText());
        assertEquals(NOW.getEpochSecond(), claims.get("iat").asLong());
        assertEquals(NOW.getEpochSecond() + 3600, claims.get("exp").asLong());

        assertEquals(List.of("Bearer access-1"), sendAuthorizations);
        JsonNode sent = json.readTree(sentBody.get()).get("message");
        assertEquals("device-token-1", sent.get("token").asText());
        assertEquals("Rent is due today", sent.get("notification").get("title").asText());
        assertEquals("₹15,000. Tap to add it or skip it.", sent.get("notification").get("body").asText());
        assertEquals("/recurring", sent.get("data").get("url").asText());
        assertEquals("recurring-due", sent.get("data").get("tag").asText());
        JsonNode android = sent.get("android");
        assertEquals("HIGH", android.get("priority").asText());
        assertEquals("21600s", android.get("ttl").asText());
        assertEquals("recurring-due", android.get("collapse_key").asText());
        assertEquals("reminders", android.get("notification").get("channel_id").asText());
        assertEquals("recurring-due", android.get("notification").get("tag").asText());
    }

    @Test
    void reusesTheAccessTokenAndRenewsItOnceAfterA401() {
        PushMessage message = new PushMessage("Hi", "", "/", null, 60, PushMessage.Urgency.NORMAL);
        assertEquals(PushSender.Delivery.DELIVERED, sender.send("device-a", message));
        assertEquals(PushSender.Delivery.DELIVERED, sender.send("device-b", message));
        assertEquals(1, tokenRequests.size(), "One access token serves many sends");
        JsonNode android = json.readTree(sentBody.get()).get("message").get("android");
        assertEquals("NORMAL", android.get("priority").asText());
        assertFalse(android.has("collapse_key"), "No tag, no collapse key");

        unauthorizedSends.set(1);
        assertEquals(PushSender.Delivery.DELIVERED, sender.send("device-c", message));
        assertEquals(2, tokenRequests.size());
        assertEquals("Bearer access-2", sendAuthorizations.getLast());

        // Still refused with a fresh token: no endless loop, just a failure.
        unauthorizedSends.set(2);
        assertEquals(PushSender.Delivery.FAILED, sender.send("device-d", message));
    }

    @Test
    void mapsFcmAnswers() {
        PushMessage message = new PushMessage("Hi", "", "/", null, 60, PushMessage.Urgency.LOW);

        sendStatus.set(404);
        sendAnswer.set("{\"error\":{\"status\":\"NOT_FOUND\",\"details\":[{\"errorCode\":\"UNREGISTERED\"}]}}");
        assertEquals(PushSender.Delivery.GONE, sender.send("uninstalled", message));

        sendStatus.set(400);
        sendAnswer.set("{\"error\":{\"status\":\"INVALID_ARGUMENT\","
                + "\"message\":\"The registration token is not a valid FCM registration token\"}}");
        assertEquals(PushSender.Delivery.GONE, sender.send("never-valid", message));

        sendStatus.set(429);
        sendAnswer.set("{\"error\":{\"status\":\"RESOURCE_EXHAUSTED\"}}");
        assertEquals(PushSender.Delivery.FAILED, sender.send("busy", message));

        sendStatus.set(503);
        sendAnswer.set("");
        assertEquals(PushSender.Delivery.FAILED, sender.send("down", message));
    }

    @Test
    void anUnreachableServiceIsAFailureNotAnException() {
        server.stop(0);
        PushMessage message = new PushMessage("Hi", "", "/", null, 60, PushMessage.Urgency.NORMAL);
        assertEquals(PushSender.Delivery.FAILED, sender.send("device", message));
    }

    private static void answer(HttpExchange exchange, int status, String body) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().add("Content-Type", "application/json");
        exchange.sendResponseHeaders(status, bytes.length == 0 ? -1 : bytes.length);
        if (bytes.length > 0) {
            exchange.getResponseBody().write(bytes);
        }
        exchange.close();
    }
}
