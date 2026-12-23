package com.financetracker.report;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Duration;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.data.domain.PageRequest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;

import com.financetracker.common.BudgetType;
import com.financetracker.cycle.CycleRepository;
import com.financetracker.cycle.CycleService;
import com.financetracker.cycle.CycleView;
import com.financetracker.expense.CategorySpend;
import com.financetracker.expense.DescriptionSpend;
import com.financetracker.expense.ExpenseRepository;
import com.financetracker.notification.Rupees;
import com.financetracker.ratelimit.RateLimitExceededException;
import com.financetracker.ratelimit.RateLimiter;
import com.financetracker.smartadd.AiClient;

/**
 * The last finished pay cycle in a few plain lines: "Saved ₹12,000 of ₹85,000 (14%)...".
 * Fifty30 works out every number itself (the facts); the AI only turns the facts into friendly
 * lines, and a line with a number that isn't in the facts throws the AI's answer away. Without AI,
 * or when it fails, the lines come from the facts directly. Kept per cycle, so the AI is asked once
 * (again only if an expense added to that cycle later changes the numbers).
 */
@Service
public class CycleSummaryService {

    /** The summary, or no cycle and no lines when there's no finished cycle with expenses yet. */
    public record CycleSummary(CycleView cycle, List<String> lines, boolean usedAi) {
        static final CycleSummary NONE = new CycleSummary(null, List.of(), false);
    }

    /** What the lines are written from, and the lines to use without AI. */
    record Facts(List<String> facts, List<String> plainLines) {
    }

    // The cycles before it that the comparison looks at.
    static final int EARLIER_CYCLES = 5;
    // A change between cycles is worth a line from 20% and from a base of ₹500.
    static final long CHANGE_BASE_PAISE = 50_000;
    static final int MAX_LINE = 160;

    private static final DateTimeFormatter DAY = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.ENGLISH);
    private static final Pattern NUMBER = Pattern.compile("\\d[\\d,]*(?:\\.\\d+)?");
    private static final Pattern BULLET = Pattern.compile("^(?:[-*•]|\\d+[.)])\\s*");

    private final CycleService cycleService;
    private final CycleRepository cycles;
    private final CycleReportService reports;
    private final ExpenseRepository expenses;
    private final AiClient ai;
    private final RateLimiter limiter;
    private final JdbcTemplate jdbc;
    private final int dailyLimit;

    public CycleSummaryService(CycleService cycleService, CycleRepository cycles, CycleReportService reports,
            ExpenseRepository expenses, AiClient ai, RateLimiter limiter, JdbcTemplate jdbc,
            @Value("${app.ai.daily-limit}") int dailyLimit) {
        this.cycleService = cycleService;
        this.cycles = cycles;
        this.reports = reports;
        this.expenses = expenses;
        this.ai = ai;
        this.limiter = limiter;
        this.jdbc = jdbc;
        this.dailyLimit = dailyLimit;
    }

    // No transaction around it: the AI can take seconds and must not hold one of the few
    // database connections. Each read and the final save run on their own.
    public CycleSummary lastCycle(UUID userId) {
        CycleView current = cycleService.getCurrent(userId);
        var finished = cycles.findContaining(userId, current.periodStart().minusDays(1));
        if (finished.isEmpty()) {
            return CycleSummary.NONE;
        }
        List<CycleHistoryItem> history = reports.history(userId, finished.get().getPeriodStart(),
                EARLIER_CYCLES + 1);
        CycleHistoryItem last = history.getLast();
        if (last.expenseCount() == 0) {
            return CycleSummary.NONE;
        }
        List<CycleHistoryItem> earlier = history.subList(0, history.size() - 1).stream()
                .filter(c -> c.expenseCount() > 0)
                .toList();
        CycleHistoryItem before = history.size() > 1 ? history.get(history.size() - 2) : null;
        CycleView cycle = last.cycle();

        Facts facts = facts(last, earlier,
                expenses.sumByCategory(userId, cycle.periodStart(), cycle.periodEnd()),
                before == null ? List.of()
                        : expenses.sumByCategory(userId, before.cycle().periodStart(), before.cycle().periodEnd()),
                expenses.sumByDescription(userId, cycle.periodStart(), cycle.periodEnd(), PageRequest.of(0, 3)));
        String hash = hash(facts.facts());

        List<Map<String, Object>> saved = jdbc.queryForList(
                "select facts_hash, lines, used_ai from cycle_summaries where user_id = ? and period_start = ?",
                userId, cycle.periodStart());
        if (!saved.isEmpty() && hash.equals(saved.getFirst().get("facts_hash"))) {
            return new CycleSummary(cycle, List.of(((String) saved.getFirst().get("lines")).split("\n")),
                    (Boolean) saved.getFirst().get("used_ai"));
        }

        Optional<List<String>> written = ai.isEnabled() && allowAi(userId) ? write(facts.facts()) : Optional.empty();
        List<String> lines = written.orElse(facts.plainLines());
        jdbc.update("""
                insert into cycle_summaries (user_id, period_start, facts_hash, lines, used_ai)
                values (?, ?, ?, ?, ?)
                on conflict (user_id, period_start) do update
                set facts_hash = excluded.facts_hash, lines = excluded.lines, used_ai = excluded.used_ai,
                    created_at = now()
                """, userId, cycle.periodStart(), hash, String.join("\n", lines), written.isPresent());
        return new CycleSummary(cycle, lines, written.isPresent());
    }

    // ---- the facts: every number is worked out here ----

    static Facts facts(CycleHistoryItem last, List<CycleHistoryItem> earlier, List<CategorySpend> categories,
            List<CategorySpend> before, List<DescriptionSpend> top) {
        CycleView cycle = last.cycle();
        List<String> facts = new ArrayList<>();
        List<String> plain = new ArrayList<>();
        facts.add("Pay cycle: %s to %s.".formatted(cycle.periodStart().format(DAY), cycle.periodEnd().format(DAY)));

        long income = cycle.incomePaise();
        long saved = last.savedPaise();
        int rate = rate(saved, income);
        String saving = saved >= 0
                ? "Saved %s of the %s income (%d%%).".formatted(rupees(saved), rupees(income), rate)
                : "Spent %s more than the %s income.".formatted(rupees(-saved), rupees(income));
        facts.add(saving);
        List<Integer> earlierRates = earlier.stream()
                .filter(c -> c.cycle().incomePaise() > 0)
                .map(c -> rate(c.savedPaise(), c.cycle().incomePaise()))
                .toList();
        boolean best = false;
        if (earlierRates.size() >= 2) {
            int average = (int) Math.round(earlierRates.stream().mapToInt(Integer::intValue).average().orElse(0));
            int top1 = earlierRates.stream().mapToInt(Integer::intValue).max().orElse(0);
            best = saved >= 0 && rate > top1;
            facts.add("Savings rate in the %d cycles before: %d%% on average, best %d%%.%s"
                    .formatted(earlierRates.size(), average, top1,
                            best ? " This cycle is the best of them." : ""));
        }
        plain.add(saving + (best ? " Your best in %d cycles.".formatted(earlierRates.size() + 1) : ""));

        String needs = bucket("Needs", last.needsSpentPaise(), cycle.needsPaise());
        String wants = bucket("Wants", last.wantsSpentPaise(), cycle.wantsPaise());
        facts.add(needs);
        facts.add(wants);
        long needsOver = last.needsSpentPaise() - cycle.needsPaise();
        long wantsOver = last.wantsSpentPaise() - cycle.wantsPaise();
        if (needsOver > 0 && wantsOver > 0) {
            plain.add("Needs went %s over plan and wants %s over.".formatted(rupees(needsOver), rupees(wantsOver)));
        } else if (needsOver > 0 || wantsOver > 0) {
            plain.add(needsOver > 0 ? needs : wants);
        } else {
            plain.add("Needs and wants both stayed within plan.");
        }
        if (last.investedPaise() > 0) {
            facts.add("Invested %s.".formatted(rupees(last.investedPaise())));
        }

        List<CategorySpend> spending = categories.stream().filter(c -> c.type() != BudgetType.INVESTMENT).toList();
        long spent = last.needsSpentPaise() + last.wantsSpentPaise();
        String biggest = null;
        if (!spending.isEmpty() && spent > 0) {
            CategorySpend first = spending.getFirst();
            biggest = "Biggest category: %s, %s (%d%% of needs and wants).".formatted(
                    first.name(), rupees(first.spentPaise()), Math.round(first.spentPaise() * 100.0 / spent));
            facts.add(biggest);
        }

        String change = change(spending, before);
        if (change != null) {
            facts.add(change);
        }
        if (!top.isEmpty()) {
            List<String> places = top.stream()
                    .map(d -> "%s %s (%s)".formatted(d.description(), rupees(d.spentPaise()),
                            d.expenseCount() == 1 ? "once" : d.expenseCount() + " times"))
                    .toList();
            facts.add("Top places and items: " + String.join(", ", places) + ".");
        }
        if (change != null) {
            plain.add(change);
        } else if (biggest != null) {
            plain.add(biggest);
        }
        return new Facts(List.copyOf(facts), List.copyOf(plain));
    }

    private static String bucket(String name, long spent, long plan) {
        return spent > plan
                ? "%s: %s spent, %s over the %s plan.".formatted(name, rupees(spent), rupees(spent - plan), rupees(plan))
                : "%s: %s spent of the %s plan, %s left.".formatted(name, rupees(spent), rupees(plan), rupees(plan - spent));
    }

    // The category that moved most from the cycle before (20% and ₹500 at least), or null.
    private static String change(List<CategorySpend> now, List<CategorySpend> before) {
        Map<String, Long> previous = new HashMap<>();
        Map<String, String> names = new HashMap<>();
        for (CategorySpend c : before) {
            if (c.type() != BudgetType.INVESTMENT) {
                previous.merge(c.categoryId().toString(), c.spentPaise(), Long::sum);
                names.putIfAbsent(c.categoryId().toString(), c.name());
            }
        }
        Map<String, Long> current = new HashMap<>();
        for (CategorySpend c : now) {
            current.merge(c.categoryId().toString(), c.spentPaise(), Long::sum);
            names.put(c.categoryId().toString(), c.name());
        }
        String pick = null;
        long pickDiff = 0;
        for (var entry : previous.entrySet()) {
            long base = entry.getValue();
            long diff = current.getOrDefault(entry.getKey(), 0L) - base;
            if (base >= CHANGE_BASE_PAISE && Math.abs(diff) * 5 >= base && Math.abs(diff) > Math.abs(pickDiff)) {
                pick = entry.getKey();
                pickDiff = diff;
            }
        }
        if (pick == null) {
            return null;
        }
        long base = previous.get(pick);
        return "Biggest change from the cycle before: %s %s from %s to %s.".formatted(names.get(pick),
                pickDiff > 0 ? "up" : "down", rupees(base), rupees(base + pickDiff));
    }

    private static int rate(long saved, long income) {
        return income <= 0 ? 0 : (int) Math.round(saved * 100.0 / income);
    }

    private static String rupees(long paise) {
        return Rupees.format(paise);
    }

    // ---- the AI writes, the facts check ----

    private Optional<List<String>> write(List<String> facts) {
        String system = """
                You write the summary of a person's last pay cycle for an Indian budgeting app.
                Write exactly 3 short lines, each under 110 characters, one per line, nothing else.
                Use only the facts given. Copy every amount and percentage exactly as written; never
                calculate, round or invent a number. Plain, warm and specific: say what went well and
                what to watch. No greetings, no emojis, no bullet points, no advice lists.""";
        return ai.complete(system, String.join("\n", facts), 300).flatMap(answer -> checked(answer, facts));
    }

    /** The AI's lines, if there are 2 or 3 of a sensible length and every number in them is in the facts. */
    public static Optional<List<String>> checked(String answer, List<String> facts) {
        Set<String> known = new HashSet<>();
        Matcher f = NUMBER.matcher(String.join(" ", facts));
        while (f.find()) {
            known.add(f.group().replace(",", ""));
        }
        List<String> lines = new ArrayList<>();
        for (String raw : answer.split("\n")) {
            String line = BULLET.matcher(raw.strip()).replaceFirst("").replaceAll("^\"|\"$", "").strip();
            if (line.isEmpty()) {
                continue;
            }
            if (line.length() > MAX_LINE) {
                return Optional.empty();
            }
            Matcher m = NUMBER.matcher(line);
            while (m.find()) {
                if (!known.contains(m.group().replace(",", "").replaceAll("\\.$", ""))) {
                    return Optional.empty();
                }
            }
            lines.add(line);
        }
        if (lines.size() > 3) {
            lines = lines.subList(0, 3);
        }
        return lines.size() >= 2 ? Optional.of(List.copyOf(lines)) : Optional.empty();
    }

    private boolean allowAi(UUID userId) {
        try {
            limiter.consume("ai-user", userId.toString(), dailyLimit, Duration.ofDays(1));
            return true;
        } catch (RateLimitExceededException e) {
            return false;
        }
    }

    static String hash(List<String> facts) {
        try {
            byte[] digest = MessageDigest.getInstance("SHA-256")
                    .digest(String.join("\n", facts).getBytes(StandardCharsets.UTF_8));
            return HexFormat.of().formatHex(digest, 0, 16);
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }
}
