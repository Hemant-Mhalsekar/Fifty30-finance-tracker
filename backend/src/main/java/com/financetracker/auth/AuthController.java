package com.financetracker.auth;

import java.time.Duration;
import java.util.Optional;
import java.util.UUID;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseCookie;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.CookieValue;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.financetracker.demo.DemoService;
import com.financetracker.ratelimit.AuthRateLimits;
import com.financetracker.web.ApiExceptionHandler.ApiError;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;

@Tag(name = "Auth")
@RestController
@RequestMapping("/api/auth")
public class AuthController {

    private static final String REFRESH_COOKIE = "refresh_token";

    private final AuthService authService;
    private final TokenService tokenService;
    private final RefreshTokenService refreshTokenService;
    private final boolean cookieSecure;
    private final AuthRateLimits rateLimits;
    private final PasswordResetService passwordResetService;
    private final DemoService demoService;

    public AuthController(AuthService authService, TokenService tokenService, RefreshTokenService refreshTokenService,
            @Value("${app.cookie.secure}") boolean cookieSecure, AuthRateLimits rateLimits,
            PasswordResetService passwordResetService, DemoService demoService) {
        this.authService = authService;
        this.tokenService = tokenService;
        this.refreshTokenService = refreshTokenService;
        this.cookieSecure = cookieSecure;
        this.rateLimits = rateLimits;
        this.passwordResetService = passwordResetService;
        this.demoService = demoService;
    }

    @Operation(summary = "Create an account",
            description = "Name is required (up to 50 characters, for the greeting). Returns an access token and"
                    + " sets the refresh cookie. 409 if the email is already registered.")
    @PostMapping("/register")
    public ResponseEntity<TokenResponse> register(
            @Valid @RequestBody RegisterRequest request, HttpServletRequest httpRequest) {
        UUID userId = authService.register(request, httpRequest);
        return ResponseEntity.status(HttpStatus.CREATED)
                .header(HttpHeaders.SET_COOKIE, refreshCookie(refreshTokenService.issue(userId)).toString())
                .body(new TokenResponse(tokenService.createAccessToken(userId)));
    }

    @Operation(summary = "Log in",
            description = "Returns an access token (paste it into Authorize) and sets the refresh cookie."
                    + " Rate limited per IP and per email.")
    @PostMapping("/login")
    public ResponseEntity<TokenResponse> login(
            @Valid @RequestBody LoginRequest request, HttpServletRequest httpRequest) {
        AuthService.LoggedIn user = authService.login(request, httpRequest);
        return ResponseEntity.ok()
                .header(HttpHeaders.SET_COOKIE, refreshCookie(refreshTokenService.issue(user.userId())).toString())
                .body(new TokenResponse(tokenService.createAccessToken(user.userId()), user.accountRestored()));
    }

    // Always 202 with no body, whether or not the email has an account, so it reveals nothing.
    @Operation(summary = "Email a password reset link",
            description = "Always 202, whether or not the email has an account.")
    @PostMapping("/forgot-password")
    public ResponseEntity<Void> forgotPassword(
            @Valid @RequestBody ForgotPasswordRequest request, HttpServletRequest httpRequest) {
        rateLimits.checkPasswordReset(httpRequest, request.email());
        passwordResetService.requestReset(request.email());
        return ResponseEntity.accepted().build();
    }

    @Operation(summary = "Set a new password with a reset link token", description = "Ends every other session.")
    @PostMapping("/reset-password")
    public ResponseEntity<Void> resetPassword(@Valid @RequestBody ResetPasswordRequest request) {
        passwordResetService.resetPassword(request.token(), request.password());
        return ResponseEntity.noContent().build();
    }

    @Operation(summary = "Try the demo",
            description = "Signs in to the shared demo account (read-only) without a password: returns an access"
                    + " token and sets the refresh cookie. 404 when this server has no demo. Rate limited per IP.")
    @PostMapping("/demo")
    public ResponseEntity<TokenResponse> demo(HttpServletRequest httpRequest) {
        rateLimits.checkDemo(httpRequest);
        UUID userId = demoService.start();
        return ResponseEntity.ok()
                .header(HttpHeaders.SET_COOKIE, refreshCookie(refreshTokenService.issue(userId)).toString())
                .body(new TokenResponse(tokenService.createAccessToken(userId)));
    }

    @Operation(summary = "Get a new access token",
            description = "Uses and rotates the refresh cookie."
                    + " A token replaced less than 2 minutes ago may be sent once more (a retry after a lost"
                    + " response, or two tabs at once); any other reuse ends every session of that user.")
    @PostMapping("/refresh")
    public ResponseEntity<?> refresh(@CookieValue(name = REFRESH_COOKIE, required = false) String refreshToken) {
        Optional<RefreshTokenService.Rotated> rotated =
                refreshToken == null ? Optional.empty() : refreshTokenService.rotate(refreshToken);

        // Unknown, expired, revoked and missing tokens all get the same response, and the cookie is cleared.
        // Returned (not thrown) so the Set-Cookie header is included.
        if (rotated.isEmpty()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                    .header(HttpHeaders.SET_COOKIE, clearedCookie().toString())
                    .body(new ApiError("Unauthorized", "Invalid refresh token"));
        }

        UUID userId = rotated.get().userId();
        return ResponseEntity.ok()
                .header(HttpHeaders.SET_COOKIE, refreshCookie(rotated.get().token()).toString())
                .body(new TokenResponse(tokenService.createAccessToken(userId)));
    }

    @Operation(summary = "Log out", description = "Revokes the refresh token and clears the cookie.")
    @PostMapping("/logout")
    public ResponseEntity<Void> logout(@CookieValue(name = REFRESH_COOKIE, required = false) String refreshToken) {
        if (refreshToken != null) {
            refreshTokenService.revoke(refreshToken);
        }
        return ResponseEntity.noContent()
                .header(HttpHeaders.SET_COOKIE, clearedCookie().toString())
                .build();
    }

    private ResponseCookie refreshCookie(String token) {
        return cookieBuilder(token)
                .maxAge(Duration.ofDays(RefreshTokenService.LIFETIME_DAYS))
                .build();
    }

    private ResponseCookie clearedCookie() {
        return cookieBuilder("").maxAge(Duration.ZERO).build();
    }

    private ResponseCookie.ResponseCookieBuilder cookieBuilder(String value) {
        return ResponseCookie.from(REFRESH_COOKIE, value)
                .httpOnly(true)
                .secure(cookieSecure)
                .sameSite("Strict")
                .path("/api/auth");
    }
}
