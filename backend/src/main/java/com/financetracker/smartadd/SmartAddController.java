package com.financetracker.smartadd;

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

@Tag(name = "Expenses")
@RestController
public class SmartAddController {

    public record ReadRequest(
            @NotBlank(message = "Text is required")
            @Size(max = 1000, message = "Text must be at most 1000 characters")
            String text,
            // True when the text came from speech recognition (it can hear "for" as 4).
            Boolean spoken) {
    }

    private final SmartAddService smartAdd;

    public SmartAddController(SmartAddService smartAdd) {
        this.smartAdd = smartAdd;
    }

    @Operation(summary = "Read expenses out of text (Smart add)",
            description = "A quick line (\"chai 40, uber 230 yesterday\") or a bank/UPI message becomes expense drafts"
                    + " to check; nothing is saved. Save each one with POST /api/expenses. categoryId is null when"
                    + " no category could be guessed; message says why there are no drafts. Send spoken: true for text from"
                    + " speech recognition: alternativeAmountPaise is then set when a \"for\" or \"to\" may have"
                    + " been heard as a digit (\"254 groceries\"), for the user to choose.")
    @PostMapping("/api/smart-add/read")
    public SmartAddService.Result read(@AuthenticationPrincipal Jwt jwt, @Valid @RequestBody ReadRequest request) {
        return smartAdd.read(UUID.fromString(jwt.getSubject()), request.text(), Boolean.TRUE.equals(request.spoken()));
    }
}
