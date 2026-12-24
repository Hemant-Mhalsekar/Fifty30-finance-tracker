package com.financetracker.goal;

import java.time.LocalDate;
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
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;

@RestController
@RequestMapping("/api/goals")
@Tag(name = "Cycles")
public class GoalController {

    public record GoalRequest(String name, Long targetPaise, Long savedPaise, LocalDate targetDate, String priority,
            String horizon, Long plannedPaise) {

        GoalService.Fields fields() {
            return new GoalService.Fields(name, targetPaise, savedPaise, targetDate, priority, horizon, plannedPaise);
        }
    }

    /** The form's live check: the goal's fields, and the id of the goal being changed (if any). */
    public record PreviewRequest(UUID id, String name, Long targetPaise, Long savedPaise, LocalDate targetDate,
            String priority, String horizon, Long plannedPaise) {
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

    @Operation(summary = "Add a saving goal",
            description = "At most 10. The date must be in the next 30 years; without one, plannedPaise (what you"
                    + " can put aside each cycle) sets it. priority HIGH, MEDIUM (default) or LOW decides which goals"
                    + " get the savings plan first; horizon SHORT or LONG, or left out to follow the date.")
    @PostMapping
    public ResponseEntity<GoalService.GoalView> create(@AuthenticationPrincipal Jwt jwt, @RequestBody GoalRequest r) {
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(goals.create(userId(jwt), r.fields()));
    }

    @Operation(summary = "Change a saving goal", description = "Full replace. A goal may keep a date that has passed.")
    @PutMapping("/{id}")
    public GoalService.GoalView update(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id,
            @RequestBody GoalRequest r) {
        return goals.update(userId(jwt), id, r.fields());
    }

    @Operation(summary = "Check a goal before saving it",
            description = "The goal as it would be (what it needs a cycle, its share of income, whether it fits, a"
                    + " realistic date), judged with the other goals (without id's, when changing one). Nothing is"
                    + " saved. Same checks as POST /api/goals; a missing name is fine here.")
    @PostMapping("/preview")
    public GoalService.GoalView preview(@AuthenticationPrincipal Jwt jwt, @RequestBody PreviewRequest r) {
        String name = r.name() == null || r.name().isBlank() ? "This goal" : r.name();
        return goals.preview(userId(jwt), r.id(), new GoalService.Fields(name, r.targetPaise(), r.savedPaise(),
                r.targetDate(), r.priority(), r.horizon(), r.plannedPaise()));
    }

    @Operation(summary = "Put money aside for a goal", description = "Adds amountPaise to what's saved so far.")
    @PostMapping("/{id}/add")
    public GoalService.GoalView add(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id,
            @RequestBody AddRequest r) {
        return goals.add(userId(jwt), id, r.amountPaise());
    }

    @Operation(summary = "Take money out of a goal", description = "At most what it has saved.")
    @PostMapping("/{id}/withdraw")
    public GoalService.GoalView withdraw(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id,
            @RequestBody AddRequest r) {
        return goals.withdraw(userId(jwt), id, r.amountPaise());
    }

    @Operation(summary = "Drop a goal", description = "It leaves the plan but keeps its money and history.")
    @PostMapping("/{id}/drop")
    public GoalService.GoalView drop(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id) {
        return goals.drop(userId(jwt), id);
    }

    @Operation(summary = "Mark a goal bought", description = "It moves to Completed with today's date.")
    @PostMapping("/{id}/bought")
    public GoalService.GoalView bought(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id) {
        return goals.bought(userId(jwt), id);
    }

    @Operation(summary = "Restore a dropped or bought goal", description = "It goes back into the plan.")
    @PostMapping("/{id}/restore")
    public GoalService.GoalView restore(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id) {
        return goals.restore(userId(jwt), id);
    }

    @Operation(summary = "Put an amount aside across goals",
            description = "In plan order (higher priority, then the sooner date), each up to what it needs this"
                    + " cycle. Returns what each got and the goals after.")
    @PostMapping("/put-aside-all")
    public GoalService.SplitResult putAsideAll(@AuthenticationPrincipal Jwt jwt, @RequestBody AddRequest r) {
        return goals.putAsideAll(userId(jwt), r.amountPaise());
    }

    @Operation(summary = "What went into a goal and when, newest first (the latest 100)")
    @GetMapping("/{id}/history")
    public List<GoalService.Contribution> history(@AuthenticationPrincipal Jwt jwt, @PathVariable UUID id) {
        return goals.history(userId(jwt), id);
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
