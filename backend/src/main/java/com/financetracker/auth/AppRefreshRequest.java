package com.financetracker.auth;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

// Never logged or echoed back. A real token is 43 characters; anything far longer is junk.
public record AppRefreshRequest(
        @NotBlank(message = "Refresh token is required")
        @Size(max = 200, message = "Invalid refresh token")
        String refreshToken) {
}
