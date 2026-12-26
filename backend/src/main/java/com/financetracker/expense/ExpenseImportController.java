package com.financetracker.expense;

import java.util.List;
import java.util.UUID;

import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.financetracker.expense.ExpenseImportService.Guess;
import com.financetracker.expense.ExpenseImportService.Line;
import com.financetracker.expense.ExpenseImportService.Result;
import com.financetracker.expense.ExpenseImportService.Row;

import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;

@Tag(name = "Expenses")
@RestController
@RequestMapping("/api/expenses/import")
public class ExpenseImportController {

    public record PreviewRequest(List<Line> rows) {
    }

    public record PreviewResponse(List<Guess> rows) {
    }

    public record ImportRequest(List<Row> rows) {
    }

    private final ExpenseImportService imports;

    public ExpenseImportController(ExpenseImportService imports) {
        this.imports = imports;
    }

    @Operation(summary = "Guess categories for statement rows",
            description = "Nothing is saved. Each row gets a category from your history or known merchants,"
                    + " and duplicate is true when it's already logged (same day, amount and description).")
    @PostMapping("/preview")
    public PreviewResponse preview(@AuthenticationPrincipal Jwt jwt, @RequestBody PreviewRequest request) {
        return new PreviewResponse(imports.preview(UUID.fromString(jwt.getSubject()), request.rows()));
    }

    @Operation(summary = "Import statement rows as expenses",
            description = "All or nothing. Rows already logged are skipped and counted.")
    @PostMapping
    public Result importRows(@AuthenticationPrincipal Jwt jwt, @RequestBody ImportRequest request) {
        return imports.importRows(UUID.fromString(jwt.getSubject()), request.rows());
    }
}
