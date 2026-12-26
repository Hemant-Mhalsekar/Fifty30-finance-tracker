package com.financetracker.report;

import java.time.Clock;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.List;
import java.util.Locale;
import java.util.UUID;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.financetracker.common.BudgetType;
import com.financetracker.expense.CategorySpend;
import com.financetracker.notification.Rupees;

/**
 * A pay cycle's report as a one-page PDF to keep or share: the plan against what was spent, where
 * the money went, the biggest expenses and the saving goals. Built from the same report as the
 * Reports page; nothing is stored.
 */
@Service
public class ReportPdfService {

    private static final DateTimeFormatter DAY = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.ENGLISH);
    private static final DateTimeFormatter SHORT = DateTimeFormatter.ofPattern("d MMM", Locale.ENGLISH);
    private static final float[] INK = {0.07f, 0.07f, 0.07f};
    private static final float[] MUTED = {0.40f, 0.40f, 0.42f};
    private static final float[] TRACK = {0.945f, 0.945f, 0.957f};
    private static final float[] LINE = {0.90f, 0.90f, 0.92f};
    private static final float[] NEED = {0.263f, 0.561f, 0.949f};
    private static final float[] WANT = {1.0f, 0.439f, 0.369f};
    private static final float[] SAVE = {0.212f, 0.722f, 0.545f};
    private static final float[] RED = {0.784f, 0.188f, 0.184f};
    private static final float[] HERO = {0.067f, 0.067f, 0.067f};
    private static final float[] WHITE = {1f, 1f, 1f};
    private static final float[] HERO_MUTED = {0.64f, 0.64f, 0.64f};
    private static final float LEFT = 48;
    private static final float RIGHT = SimplePdf.WIDTH - 48;

    private record Big(LocalDate date, String description, String category, long amountPaise) {
    }

    private record GoalLine(String name, long savedPaise, long targetPaise) {
    }

    private final CycleReportService reports;
    private final JdbcTemplate jdbc;
    private final Clock clock;

    public ReportPdfService(CycleReportService reports, JdbcTemplate jdbc, Clock clock) {
        this.reports = reports;
        this.jdbc = jdbc;
        this.clock = clock;
    }

    /** The cycle containing date, or the current one when date is null. */
    @Transactional
    public byte[] pdf(UUID userId, LocalDate date) {
        CycleReport r = date == null ? reports.currentReport(userId) : reports.reportForDate(userId, date);
        var c = r.cycle();
        List<Big> biggest = jdbc.query("""
                select e.expense_date, e.description, c.name, e.amount_paise
                from expenses e join categories c on c.id = e.category_id
                where e.user_id = ? and e.expense_date between ? and ? and e.category_type <> 'INVESTMENT'
                order by e.amount_paise desc, e.expense_date desc
                limit 8
                """, (rs, i) -> new Big(rs.getObject(1, LocalDate.class), rs.getString(2), rs.getString(3),
                rs.getLong(4)), userId, c.periodStart(), c.periodEnd());
        List<GoalLine> goals = jdbc.query("""
                select name, saved_paise, target_paise from saving_goals
                where user_id = ? and dropped_at is null
                order by (saved_paise >= target_paise), target_date
                limit 6
                """, (rs, i) -> new GoalLine(rs.getString(1), rs.getLong(2), rs.getLong(3)), userId);

        SimplePdf pdf = new SimplePdf();
        float y = 60;
        pdf.text(LEFT, y, 22, true, "Fifty30", INK);
        pdf.textRight(RIGHT, y, 10, false, "Pay cycle report", MUTED);
        y += 22;
        boolean current = r.days().remaining() > 0;
        pdf.text(LEFT, y, 11, false, c.periodStart().format(DAY) + " - " + c.periodEnd().format(DAY)
                + (current ? "  (day " + r.days().elapsed() + " of " + r.days().total() + ", so far)" : ""), MUTED);

        // The dark summary band: income, spent, saved.
        y += 20;
        pdf.rect(LEFT, y, RIGHT - LEFT, 92, HERO);
        long income = c.salaryPaise() + c.bonusPaise();
        long spent = r.needs().spentPaise() + r.wants().spentPaise();
        float col = (RIGHT - LEFT) / 3;
        String[][] tiles = {
            {"Income", money(income)},
            {"Needs + wants spent", money(spent)},
            {r.savings().deficit() ? "Over your income" : current ? "Saved if you stop now" : "Saved",
                money(Math.abs(r.savings().savedPaise()))},
        };
        for (int i = 0; i < 3; i++) {
            pdf.text(LEFT + 18 + col * i, y + 32, 10, false, tiles[i][0], HERO_MUTED);
            pdf.text(LEFT + 18 + col * i, y + 62, 20, true, tiles[i][1], i == 2 && r.savings().deficit() ? WANT : WHITE);
        }
        pdf.text(LEFT + 18, y + 82, 9, false, "Plan " + c.needsPct() + "/" + c.wantsPct() + "/" + c.savingsPct()
                + (c.bonusPaise() > 0 ? "  |  includes a bonus of " + money(c.bonusPaise()) : ""), HERO_MUTED);
        y += 92 + 34;

        // The plan, bucket by bucket.
        pdf.text(LEFT, y, 14, true, "Your plan", INK);
        y += 22;
        y = bucket(pdf, y, "Needs", r.needs().spentPaise(), r.needs().allocatedPaise(), NEED);
        y = bucket(pdf, y, "Wants", r.wants().spentPaise(), r.wants().allocatedPaise(), WANT);
        y = bucket(pdf, y, "Savings", Math.max(0, r.savings().savedPaise()), r.savings().plannedPaise(), SAVE);
        if (r.savings().investedPaise() > 0) {
            pdf.text(LEFT, y, 9, false, money(r.savings().investedPaise()) + " of it invested.", MUTED);
            y += 14;
        }
        y += 14;

        // Where the money went: top categories as bars.
        List<CategorySpend> spending = r.categories().stream()
                .filter(cs -> cs.type() != BudgetType.INVESTMENT && cs.spentPaise() > 0)
                .sorted((a, b) -> Long.compare(b.spentPaise(), a.spentPaise()))
                .limit(8)
                .toList();
        float half = (RIGHT - LEFT - 24) / 2;
        float top = y;
        pdf.text(LEFT, y, 14, true, "Where the money went", INK);
        y += 20;
        if (spending.isEmpty()) {
            pdf.text(LEFT, y, 10, false, "Nothing logged in this cycle.", MUTED);
            y += 16;
        }
        long most = spending.isEmpty() ? 1 : spending.get(0).spentPaise();
        for (CategorySpend cs : spending) {
            pdf.text(LEFT, y, 10, false, SimplePdf.fit(cs.name(), 10, false, half - 80), INK);
            pdf.textRight(LEFT + half, y, 10, true, money(cs.spentPaise()), INK);
            pdf.rect(LEFT, y + 5, half, 5, TRACK);
            pdf.rect(LEFT, y + 5, Math.max(2, half * cs.spentPaise() / most), 5,
                    cs.type() == BudgetType.NEED ? NEED : WANT);
            y += 26;
        }

        // Biggest expenses, beside it.
        float right = LEFT + half + 24;
        float y2 = top;
        pdf.text(right, y2, 14, true, "Biggest expenses", INK);
        y2 += 20;
        if (biggest.isEmpty()) {
            pdf.text(right, y2, 10, false, "None yet.", MUTED);
            y2 += 16;
        }
        for (Big b : biggest) {
            pdf.text(right, y2, 10, false, SimplePdf.fit(b.description(), 10, false, half - 80), INK);
            pdf.textRight(RIGHT, y2, 10, true, money(b.amountPaise()), INK);
            pdf.text(right, y2 + 12, 8, false, b.date().format(SHORT) + "  |  " + b.category(), MUTED);
            y2 += 26;
        }
        y = Math.max(y, y2) + 16;

        // Saving goals, if any.
        if (!goals.isEmpty() && y < SimplePdf.HEIGHT - 140) {
            pdf.line(LEFT, y - 8, RIGHT, y - 8, LINE);
            y += 10;
            pdf.text(LEFT, y, 14, true, "Saving goals", INK);
            y += 20;
            for (GoalLine g : goals) {
                if (y > SimplePdf.HEIGHT - 70) {
                    break;
                }
                long pct = g.targetPaise() > 0 ? Math.min(100, g.savedPaise() * 100 / g.targetPaise()) : 0;
                pdf.text(LEFT, y, 10, false, SimplePdf.fit(g.name(), 10, false, 220), INK);
                pdf.textRight(RIGHT, y, 10, false, money(g.savedPaise()) + " of " + money(g.targetPaise()) + "  (" + pct
                        + "%)", INK);
                pdf.rect(LEFT, y + 5, RIGHT - LEFT, 5, TRACK);
                pdf.rect(LEFT, y + 5, Math.max(2, (RIGHT - LEFT) * pct / 100f), 5, SAVE);
                y += 24;
            }
        }

        pdf.text(LEFT, SimplePdf.HEIGHT - 36, 8, false,
                "Made by Fifty30 on " + LocalDate.now(clock).format(DAY) + ". Amounts in Indian rupees (Rs).", MUTED);
        return pdf.bytes();
    }

    private static float bucket(SimplePdf pdf, float y, String name, long spent, long plan, float[] color) {
        boolean over = !"Savings".equals(name) && spent > plan;
        pdf.text(LEFT, y, 11, true, name, INK);
        String detail = "Savings".equals(name)
                ? money(spent) + " of " + money(plan) + " planned"
                : money(spent) + " of " + money(plan) + (over ? "  -  over by " + money(spent - plan)
                        : "  -  " + money(plan - spent) + " left");
        pdf.textRight(RIGHT, y, 10, false, detail, over ? RED : INK);
        pdf.rect(LEFT, y + 6, RIGHT - LEFT, 7, TRACK);
        float share = plan > 0 ? Math.min(1f, (float) spent / plan) : 0;
        pdf.rect(LEFT, y + 6, Math.max(share > 0 ? 2 : 0, (RIGHT - LEFT) * share), 7, over ? RED : color);
        return y + 30;
    }

    private static String money(long paise) {
        // Whole rupees read better on paper; the app shows the paise.
        long rounded = Math.round(paise / 100.0) * 100;
        return Rupees.format(rounded).replace("₹", "Rs ");
    }
}
