package com.financetracker.notification;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.nio.charset.StandardCharsets;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.Map;

import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import tools.jackson.databind.json.JsonMapper;

class FcmServiceAccountTest {

    private static final JsonMapper JSON = JsonMapper.builder().build();
    private static String pem;

    @BeforeAll
    static void makeKey() throws Exception {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
        generator.initialize(2048);
        KeyPair keys = generator.generateKeyPair();
        // The way Firebase writes it in the downloaded file: PKCS#8 PEM with \n line breaks.
        pem = "-----BEGIN PRIVATE KEY-----\n"
                + Base64.getMimeEncoder(64, "\n".getBytes(StandardCharsets.US_ASCII))
                        .encodeToString(keys.getPrivate().getEncoded())
                + "\n-----END PRIVATE KEY-----\n";
    }

    @Test
    void readsTheDownloadedJsonOrItsBase64() {
        String file = file(Map.of());
        FcmServiceAccount fromJson = FcmServiceAccount.parse(file, JSON);
        assertEquals("fifty30-test", fromJson.projectId());
        assertEquals("sender@fifty30-test.iam.gserviceaccount.com", fromJson.clientEmail());
        assertEquals(FcmServiceAccount.GOOGLE_TOKEN_URI, fromJson.tokenUri());

        String base64 = Base64.getEncoder().encodeToString(file.getBytes(StandardCharsets.UTF_8));
        assertEquals("fifty30-test", FcmServiceAccount.parse("  " + base64 + "\n", JSON).projectId());

        // The key never shows up in logs or error messages by accident.
        assertFalse(fromJson.toString().contains("PRIVATE"));
        assertFalse(fromJson.toString().contains("sender@"));
    }

    @Test
    void refusesAnythingItCouldNotSendWith() {
        assertRefused("not json and not base64 !!!", "neither JSON nor base64");
        assertRefused("{oops", "not valid JSON");
        assertRefused(file(Map.of("type", "authorized_user")), "type must be service_account");
        assertRefused(file(Map.of("client_email", "")), "client_email is missing");
        assertRefused(file(Map.of("private_key", "-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----\n")),
                "private_key is not a PKCS#8 RSA key");
        // The signed assertion is only ever sent to Google's own token endpoint.
        assertRefused(file(Map.of("token_uri", "https://evil.example/token")), "token_uri must be");
        assertRefused(file(Map.of("project_id", "../../etc")), "project_id");
    }

    private static void assertRefused(String value, String why) {
        IllegalArgumentException e = assertThrows(IllegalArgumentException.class,
                () -> FcmServiceAccount.parse(value, JSON));
        assertTrue(e.getMessage().contains(why), e.getMessage());
        assertFalse(e.getMessage().contains("BEGIN PRIVATE KEY"), "The key must not be in the message");
    }

    private static String file(Map<String, String> overrides) {
        Map<String, String> fields = new LinkedHashMap<>();
        fields.put("type", "service_account");
        fields.put("project_id", "fifty30-test");
        fields.put("private_key_id", "abc123");
        fields.put("private_key", pem);
        fields.put("client_email", "sender@fifty30-test.iam.gserviceaccount.com");
        fields.put("token_uri", "https://oauth2.googleapis.com/token");
        fields.putAll(overrides);
        return JSON.writeValueAsString(fields);
    }
}
