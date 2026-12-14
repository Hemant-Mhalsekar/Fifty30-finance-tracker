package com.financetracker.auth;

// What the Android app gets: both tokens in the body (it keeps the refresh token in Android's
// encrypted storage). accountRestored: this login cancelled a scheduled account deletion.
public record AppTokenResponse(String accessToken, String refreshToken, boolean accountRestored) {
}
