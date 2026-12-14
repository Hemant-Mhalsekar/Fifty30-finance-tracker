package com.financetracker.notification;

import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyFactory;
import java.security.PrivateKey;
import java.security.Signature;
import java.security.spec.PKCS8EncodedKeySpec;
import java.time.Instant;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.Map;

import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * The Firebase service account the server sends notifications as (the JSON file from Firebase
 * console > Project settings > Service accounts). It signs short-lived JWTs (RS256) that Google's
 * token endpoint swaps for an OAuth access token (RFC 7523), so no Google library is needed.
 */
public record FcmServiceAccount(String projectId, String clientEmail, PrivateKey privateKey, URI tokenUri) {

    static final URI GOOGLE_TOKEN_URI = URI.create("https://oauth2.googleapis.com/token");
    static final String SCOPE = "https://www.googleapis.com/auth/firebase.messaging";

    /**
     * Reads the service account from the FIREBASE_SERVICE_ACCOUNT value: the JSON itself, or the
     * JSON in base64 (easier to paste into a dashboard as one line). Anything wrong is an
     * IllegalArgumentException, which stops startup, like a malformed JWT_SECRET.
     */
    public static FcmServiceAccount parse(String value, JsonMapper json) {
        String text = value.trim();
        if (!text.startsWith("{")) {
            try {
                // Line breaks from a pasted, wrapped value are fine; anything else is not base64.
                text = new String(Base64.getDecoder().decode(text.replaceAll("\\s", "")), StandardCharsets.UTF_8)
                        .trim();
            } catch (IllegalArgumentException e) {
                throw invalid("it is neither JSON nor base64");
            }
        }
        JsonNode node;
        try {
            node = json.readTree(text);
        } catch (JacksonException e) {
            throw invalid("it is not valid JSON");
        }
        if (!"service_account".equals(field(node, "type"))) {
            throw invalid("type must be service_account");
        }
        String projectId = required(node, "project_id");
        String clientEmail = required(node, "client_email");
        String pem = required(node, "private_key");
        // The token endpoint is in the file, but the server only ever posts the signed
        // assertion to Google's own endpoint.
        String tokenUri = field(node, "token_uri");
        if (tokenUri != null && !GOOGLE_TOKEN_URI.toString().equals(tokenUri)) {
            throw invalid("token_uri must be " + GOOGLE_TOKEN_URI);
        }
        if (!projectId.matches("[a-z0-9-]{4,40}")) {
            throw invalid("project_id is not a Firebase project id");
        }
        return new FcmServiceAccount(projectId, clientEmail, rsaKey(pem), GOOGLE_TOKEN_URI);
    }

    /** A JWT asking for FCM access, valid for an hour from now, signed with the account's key. */
    String signedAssertion(Instant now, JsonMapper json) {
        Map<String, Object> header = new LinkedHashMap<>();
        header.put("alg", "RS256");
        header.put("typ", "JWT");
        Map<String, Object> claims = new LinkedHashMap<>();
        claims.put("iss", clientEmail);
        claims.put("scope", SCOPE);
        claims.put("aud", tokenUri.toString());
        claims.put("iat", now.getEpochSecond());
        claims.put("exp", now.getEpochSecond() + 3600);
        String signingInput = base64Url(json.writeValueAsString(header).getBytes(StandardCharsets.UTF_8)) + "."
                + base64Url(json.writeValueAsString(claims).getBytes(StandardCharsets.UTF_8));
        try {
            Signature signature = Signature.getInstance("SHA256withRSA");
            signature.initSign(privateKey);
            signature.update(signingInput.getBytes(StandardCharsets.US_ASCII));
            return signingInput + "." + base64Url(signature.sign());
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException("Could not sign the FCM access request", e);
        }
    }

    // Never print the key, even by accident in a log line.
    @Override
    public String toString() {
        return "FcmServiceAccount[projectId=" + projectId + "]";
    }

    private static PrivateKey rsaKey(String pem) {
        String base64 = pem.replace("-----BEGIN PRIVATE KEY-----", "")
                .replace("-----END PRIVATE KEY-----", "")
                .replaceAll("\\s", "");
        try {
            byte[] der = Base64.getDecoder().decode(base64);
            PrivateKey key = KeyFactory.getInstance("RSA").generatePrivate(new PKCS8EncodedKeySpec(der));
            // Sign once now, so a broken key stops startup instead of every notification later.
            Signature signature = Signature.getInstance("SHA256withRSA");
            signature.initSign(key);
            signature.update(new byte[] {1});
            signature.sign();
            return key;
        } catch (IllegalArgumentException | GeneralSecurityException e) {
            throw invalid("private_key is not a PKCS#8 RSA key");
        }
    }

    private static String required(JsonNode node, String name) {
        String value = field(node, name);
        if (value == null || value.isBlank()) {
            throw invalid(name + " is missing");
        }
        return value;
    }

    private static String field(JsonNode node, String name) {
        JsonNode value = node.get(name);
        return value == null || value.isNull() ? null : value.asText();
    }

    static String base64Url(byte[] bytes) {
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    private static IllegalArgumentException invalid(String why) {
        return new IllegalArgumentException("FIREBASE_SERVICE_ACCOUNT is not usable: " + why);
    }
}
