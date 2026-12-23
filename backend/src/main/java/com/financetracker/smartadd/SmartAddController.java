package com.financetracker.smartadd;

import java.io.IOException;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestPart;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.server.ResponseStatusException;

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

    public static final String CHOOSE_PICTURE = "Choose a picture";
    public static final String NOT_A_PICTURE = "That isn't a JPEG, PNG or WebP picture";
    public static final String PICTURE_TOO_BIG = "The picture must be at most 3 MB";
    static final long MAX_IMAGE_BYTES = 3L * 1024 * 1024;

    @Operation(summary = "Read expenses out of a photo (Smart add)",
            description = "A photo of a bill or receipt, or a screenshot of a payment (UPI app, bank SMS), as the"
                    + " multipart part \"image\" (JPEG, PNG or WebP, at most 3 MB; shrink it first, about 1600 px"
                    + " is plenty). The AI reads it into the same drafts as POST /api/smart-add/read; nothing is"
                    + " saved, and the picture is not stored.")
    @PostMapping(path = "/api/smart-add/image", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public SmartAddService.Result readImage(@AuthenticationPrincipal Jwt jwt,
            @RequestPart(name = "image", required = false) MultipartFile image) throws IOException {
        if (image == null || image.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, CHOOSE_PICTURE);
        }
        if (image.getSize() > MAX_IMAGE_BYTES) {
            throw new ResponseStatusException(HttpStatus.PAYLOAD_TOO_LARGE, PICTURE_TOO_BIG);
        }
        byte[] bytes = image.getBytes();
        String type = imageType(bytes);
        if (type == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, NOT_A_PICTURE);
        }
        return smartAdd.readImage(UUID.fromString(jwt.getSubject()), type, bytes);
    }

    /** The picture's type from its first bytes (the name and the declared type can be anything). */
    static String imageType(byte[] b) {
        if (b.length > 3 && (b[0] & 0xFF) == 0xFF && (b[1] & 0xFF) == 0xD8 && (b[2] & 0xFF) == 0xFF) {
            return "image/jpeg";
        }
        if (b.length > 8 && (b[0] & 0xFF) == 0x89 && b[1] == 'P' && b[2] == 'N' && b[3] == 'G') {
            return "image/png";
        }
        if (b.length > 12 && b[0] == 'R' && b[1] == 'I' && b[2] == 'F' && b[3] == 'F'
                && b[8] == 'W' && b[9] == 'E' && b[10] == 'B' && b[11] == 'P') {
            return "image/webp";
        }
        return null;
    }
}
