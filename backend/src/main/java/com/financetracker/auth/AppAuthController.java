package com.financetracker.auth;

import java.util.Optional;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.demo.DemoService;
import com.financetracker.ratelimit.AuthRateLimits;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;

/**
 * Sign-in for the Android app. The same accounts, rate limits, 30-day refresh tokens, rotation,
 * 2-minute retry grace and reuse detection as the website; only the transport differs: the
 * refresh token travels in the JSON body instead of an HttpOnly cookie, because a native app has
 * no cookie jar it can protect and keeps the token in Android's encrypted storage instead.
 */
@Tag(name = "Auth")
@RestController
@RequestMapping("/api/auth/app")
public class AppAuthController {

    private final AuthService authService;
    private final TokenService tokenService;
    private final RefreshTokenService refreshTokenService;
    private final AuthRateLimits rateLimits;
    private final DemoService demoService;

    public AppAuthController(AuthService authService, TokenService tokenService,
            RefreshTokenService refreshTokenService, AuthRateLimits rateLimits, DemoService demoService) {
        this.authService = authService;
        this.tokenService = tokenService;
        this.refreshTokenService = refreshTokenService;
        this.rateLimits = rateLimits;
        this.demoService = demoService;
    }

    @Operation(summary = "Create an account (app)",
            description = "Like /api/auth/register, but both tokens come back in the body.")
    @PostMapping("/register")
    public ResponseEntity<AppTokenResponse> register(
            @Valid @RequestBody RegisterRequest request, HttpServletRequest httpRequest) {
        UUID userId = authService.register(request, httpRequest);
        return ResponseEntity.status(HttpStatus.CREATED).body(tokensFor(userId, false));
    }

    @Operation(summary = "Log in (app)", description = "Like /api/auth/login, but both tokens come back in the body.")
    @PostMapping("/login")
    public AppTokenResponse login(@Valid @RequestBody LoginRequest request, HttpServletRequest httpRequest) {
        AuthService.LoggedIn user = authService.login(request, httpRequest);
        return tokensFor(user.userId(), user.accountRestored());
    }

    @Operation(summary = "Try the demo (app)",
            description = "Like /api/auth/demo, but both tokens come back in the body.")
    @PostMapping("/demo")
    public AppTokenResponse demo(HttpServletRequest httpRequest) {
        rateLimits.checkDemo(httpRequest);
        return tokensFor(demoService.start(), false);
    }

    @Operation(summary = "Get new tokens (app)",
            description = "Send the refresh token; it is replaced by a new one, which the app must store."
                    + " Sending a replaced token again within 2 minutes is allowed once (a lost response);"
                    + " any other reuse ends every session of that user.")
    @PostMapping("/refresh")
    public AppTokenResponse refresh(@Valid @RequestBody AppRefreshRequest request) {
        Optional<RefreshTokenService.Rotated> rotated = refreshTokenService.rotate(request.refreshToken());
        // Unknown, expired, revoked: all the same answer.
        RefreshTokenService.Rotated next = rotated
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid refresh token"));
        return new AppTokenResponse(tokenService.createAccessToken(next.userId()), next.token(), false);
    }

    @Operation(summary = "Log out (app)", description = "Revokes the refresh token. An unknown token is not an error.")
    @PostMapping("/logout")
    public ResponseEntity<Void> logout(@Valid @RequestBody AppRefreshRequest request) {
        refreshTokenService.revoke(request.refreshToken());
        return ResponseEntity.noContent().build();
    }

    private AppTokenResponse tokensFor(UUID userId, boolean restored) {
        return new AppTokenResponse(tokenService.createAccessToken(userId), refreshTokenService.issue(userId), restored);
    }
}
