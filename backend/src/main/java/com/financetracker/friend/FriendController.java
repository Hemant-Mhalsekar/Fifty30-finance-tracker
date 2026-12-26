package com.financetracker.friend;

import java.util.List;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

import com.financetracker.expense.ExpenseView;
import com.financetracker.friend.FriendService.FriendView;
import com.financetracker.friend.FriendService.History;
import com.financetracker.friend.FriendService.ShareInput;
import com.financetracker.friend.FriendService.Split;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;

@Tag(name = "Friends and splits")
@RestController
public class FriendController {

    public record NameRequest(String name) {
    }

    public record SettleRequest(Long amountPaise) {
    }

    public record SplitRequest(List<ShareInput> shares) {
    }

    private final FriendService friends;

    public FriendController(FriendService friends) {
        this.friends = friends;
    }

    private static UUID user(Jwt jwt) {
        return UUID.fromString(jwt.getSubject());
    }

    @Operation(summary = "Friends and what each owes you", description = "Those who owe the most first.")
    @GetMapping("/api/friends")
    public List<FriendView> list(@AuthenticationPrincipal Jwt jwt) {
        return friends.list(user(jwt));
    }

    @Operation(summary = "Add a friend", description = "Just a name: friends don't need a Fifty30 account.")
    @PostMapping("/api/friends")
    public ResponseEntity<FriendView> create(@AuthenticationPrincipal Jwt jwt, @RequestBody NameRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(friends.create(user(jwt), request.name()));
    }

    @Operation(summary = "Remove a friend", description = "Only when they owe nothing.")
    @DeleteMapping("/api/friends/{id}")
    public ResponseEntity<Void> delete(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id) {
        friends.delete(user(jwt), id);
        return ResponseEntity.noContent().build();
    }

    @Operation(summary = "A friend's shares and payments", description = "Newest first, at most 200.")
    @GetMapping("/api/friends/{id}/history")
    public History history(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id) {
        return friends.history(user(jwt), id);
    }

    @Operation(summary = "Settle up", description = "They paid you back: everything they owe unless an amount is given.")
    @PostMapping("/api/friends/{id}/settle")
    public FriendView settle(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id,
            @RequestBody(required = false) SettleRequest request) {
        return friends.settle(user(jwt), id, request == null ? null : request.amountPaise());
    }

    @Operation(summary = "An expense's split", description = "The whole amount, your share and each friend's.")
    @GetMapping("/api/expenses/{id}/split")
    public Split split(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id) {
        return friends.split(user(jwt), id);
    }

    @Operation(summary = "Split an expense",
            description = "The whole amount stays; your share becomes what the friends' shares leave. No shares un-splits it.")
    @PutMapping("/api/expenses/{id}/split")
    public ExpenseView setSplit(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id,
            @RequestBody SplitRequest request) {
        return friends.setSplit(user(jwt), id, request.shares());
    }
}
