package com.financetracker.ask;

import java.util.UUID;

import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

@RestController
@Tag(name = "Expenses")
public class AskController {

    public record AskRequest(
            @NotBlank(message = "Question is required")
            @Size(max = 300, message = "Question must be at most 300 characters")
            String question) {
    }

    private final AskService ask;

    public AskController(AskService ask) {
        this.ask = ask;
    }

    @Operation(summary = "Ask about your spending in plain words",
            description = "\"How much did I spend on Swiggy this month?\" The AI only turns the question into a filter"
                    + " (dates, category, type, words in the description, an optional breakdown by category or"
                    + " payee); Fifty30 runs the search and writes the answer from its own totals. filter is what was"
                    + " searched, so the same expenses can be listed with GET /api/expenses. Without AI, or when the"
                    + " question isn't about spending, answer is null and message says why. Nothing is saved.")
    @PostMapping("/api/ask")
    public AskService.Result ask(@AuthenticationPrincipal Jwt jwt, @Valid @RequestBody AskRequest request) {
        return ask.ask(UUID.fromString(jwt.getSubject()), request.question().strip());
    }
}
