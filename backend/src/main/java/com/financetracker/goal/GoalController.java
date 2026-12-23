package com.financetracker.goal;

import java.time.LocalDate;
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
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;

@RestController
@RequestMapping("/api/goals")
@Tag(name = "Cycles")
public class GoalController {

    public record GoalRequest(String name, Long targetPaise, Long savedPaise, LocalDate targetDate) {
    }

    public record AddRequest(Long amountPaise) {
    }

    private final GoalService goals;

    public GoalController(GoalService goals) {
        this.goals = goals;
    }

    @Operation(summary = "Saving goals with their plans",
            description = "Each goal with what's left and what to put aside each pay cycle (split over the cycles"
                    + " until its date, this one included), all of them together, this cycle's savings plan, and"
                    + " the average actually saved in the last 3 finished cycles with expenses (null before any).")
    @GetMapping
    public GoalService.Overview list(@AuthenticationPrincipal Jwt jwt) {
        return goals.overview(userId(jwt));
    }

    @Operation(summary = "Add a saving goal", description = "At most 10. The date must be in the next 30 years.")
    @PostMapping
    public ResponseEntity<GoalService.GoalView> create(@AuthenticationPrincipal Jwt jwt, @RequestBody GoalRequest r) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(goals.create(userId(jwt), r.name(), r.targetPaise(), r.savedPaise(), r.targetDate()));
    }

    @Operation(summary = "Change a saving goal", description = "Full replace. A goal may keep a date that has passed.")
    @PutMapping("/{id}")
    public GoalService.GoalView update(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id,
            @RequestBody GoalRequest r) {
        return goals.update(userId(jwt), id, r.name(), r.targetPaise(), r.savedPaise(), r.targetDate());
    }

    @Operation(summary = "Put money aside for a goal", description = "Adds amountPaise to what's saved so far.")
    @PostMapping("/{id}/add")
    public GoalService.GoalView add(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id,
            @RequestBody AddRequest r) {
        return goals.add(userId(jwt), id, r.amountPaise());
    }

    @Operation(summary = "Delete a saving goal")
    @DeleteMapping("/{id}")
    public ResponseEntity<Void> delete(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id) {
        goals.delete(userId(jwt), id);
        return ResponseEntity.noContent().build();
    }

    @Operation(summary = "A few lines on reaching the goals",
            description = "From Fifty30's own numbers (what each goal needs a cycle, the savings plan, what was"
                    + " actually saved lately, the biggest wants last cycle). With AI on, the AI words them; an"
                    + " answer with any other number is thrown away (usedAi false). 409 without an unfinished goal.")
    @GetMapping("/coach")
    public GoalService.Coach coach(@AuthenticationPrincipal Jwt jwt) {
        return goals.coach(userId(jwt));
    }

    private static UUID userId(Jwt jwt) {
        return UUID.fromString(jwt.getSubject());
    }
}
