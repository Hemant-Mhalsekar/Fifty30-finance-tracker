package com.financetracker.demo;

import java.util.Set;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.web.servlet.HandlerInterceptor;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

/** The demo account can read everything and change nothing, so every visitor sees the same data. */
@Component
public class DemoReadOnlyInterceptor implements HandlerInterceptor {

    public static final String READ_ONLY_MESSAGE =
            "The demo is read-only. Create your own account to add and change expenses.";

    private static final Set<String> READ_METHODS = Set.of("GET", "HEAD", "OPTIONS");

    // Signing in and out still work in the demo. Setup too, so the account can be prepared like any
    // other: it can only happen once (a second try is a 409), and visitors never see it.
    private static final Set<String> ALLOWED_PATHS = Set.of(
            "/api/auth/demo", "/api/auth/refresh", "/api/auth/logout",
            "/api/auth/app/refresh", "/api/auth/app/logout", "/api/auth/app/demo", "/api/onboarding", "/api/ask", "/api/goals/preview",
            "/api/reports/insights",
            // Smart add only reads; saving its drafts is refused like any other change.
            "/api/smart-add/read", "/api/smart-add/image",
            // CSV import's preview only guesses categories; importing is refused.
            "/api/expenses/import/preview");

    private final DemoAccount demo;

    /** Paths the demo account may still send changes to (also used by the API docs). */
    public static boolean allowsChanges(String path) {
        return ALLOWED_PATHS.contains(path);
    }

    public DemoReadOnlyInterceptor(DemoAccount demo) {
        this.demo = demo;
    }

    @Override
    public boolean preHandle(HttpServletRequest request, HttpServletResponse response, Object handler) {
        if (!demo.isEnabled() || READ_METHODS.contains(request.getMethod())
                || ALLOWED_PATHS.contains(request.getRequestURI())) {
            return true;
        }
        Authentication authentication = SecurityContextHolder.getContext().getAuthentication();
        if (authentication != null && authentication.getPrincipal() instanceof Jwt jwt
                && demo.isDemo(parse(jwt.getSubject()))) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, READ_ONLY_MESSAGE);
        }
        return true;
    }

    private static UUID parse(String subject) {
        try {
            return subject == null ? null : UUID.fromString(subject);
        } catch (IllegalArgumentException e) {
            return null;
        }
    }
}
