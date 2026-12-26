package com.financetracker.networth;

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

import com.financetracker.networth.NetWorthService.AccountInput;
import com.financetracker.networth.NetWorthService.AccountView;
import com.financetracker.networth.NetWorthService.NetWorth;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;

@Tag(name = "Net worth")
@RestController
public class NetWorthController {

    private final NetWorthService netWorth;

    public NetWorthController(NetWorthService netWorth) {
        this.netWorth = netWorth;
    }

    private static UUID user(Jwt jwt) {
        return UUID.fromString(jwt.getSubject());
    }

    @Operation(summary = "Net worth now and month by month",
            description = "Accounts with today's balances (the last typed one moved by expenses paid from it),"
                    + " what friends owe you, and up to 12 months of history.")
    @GetMapping("/api/net-worth")
    public NetWorth get(@AuthenticationPrincipal Jwt jwt) {
        return netWorth.netWorth(user(jwt));
    }

    @Operation(summary = "Add an account", description = "Something you have, or a card or loan you owe on.")
    @PostMapping("/api/accounts")
    public ResponseEntity<AccountView> create(@AuthenticationPrincipal Jwt jwt, @RequestBody AccountInput input) {
        return ResponseEntity.status(HttpStatus.CREATED).body(netWorth.create(user(jwt), input));
    }

    @Operation(summary = "Change an account", description = "A balance different from today's is typed in as a new one.")
    @PutMapping("/api/accounts/{id}")
    public AccountView update(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id, @RequestBody AccountInput input) {
        return netWorth.update(user(jwt), id, input);
    }

    @Operation(summary = "Remove an account", description = "Expenses paid from it stay, without the account.")
    @DeleteMapping("/api/accounts/{id}")
    public ResponseEntity<Void> delete(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id) {
        netWorth.delete(user(jwt), id);
        return ResponseEntity.noContent().build();
    }
}
