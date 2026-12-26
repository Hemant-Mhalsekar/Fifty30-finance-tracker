package com.financetracker.networth;

import java.time.Clock;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.YearMonth;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.expense.AccountCheck;

/**
 * Net worth: accounts you have minus accounts you owe, plus what friends owe you. Balances are
 * typed in; an expense paid from an account moves that account's balance until the next one is
 * typed (down for money you have, up for a card or loan).
 */
@Service
public class NetWorthService implements AccountCheck {

    public static final int MAX_ACCOUNTS = 50;
    public static final int HISTORY_MONTHS = 12;
    public static final long MAX_BALANCE = 100_000_000_000L;
    public static final String NAME_REQUIRED = "Name is required";
    public static final String NAME_LENGTH = "Name must be at most 50 characters";
    public static final String KIND_REQUIRED = "Kind is required";
    public static final String BALANCE_REQUIRED = "Balance is required";
    public static final String BALANCE_RANGE = "Balance must be between -₹1,00,00,00,000 and ₹1,00,00,00,000";
    public static final String DUPLICATE = "You already have an account with that name";
    public static final String TOO_MANY = "That's the most accounts you can add";
    public static final String NOT_FOUND = "Account not found";

    public enum Kind {
        BANK, CASH, WALLET, INVESTMENT, GOLD, PROPERTY, OTHER_ASSET, CREDIT_CARD, LOAN, OTHER_LOAN;

        /** Money you owe: a card or a loan. */
        public boolean liability() {
            return this == CREDIT_CARD || this == LOAN || this == OTHER_LOAN;
        }
    }

    /**
     * One account now: balancePaise is today's (the last typed balance moved by expenses paid from
     * it since), typedPaise and typedOn the last one typed.
     */
    public record AccountView(UUID id, String name, Kind kind, boolean liability, long balancePaise, long typedPaise,
            LocalDate typedOn, long spentSincePaise) {
    }

    public record MonthPoint(String month, long netWorthPaise) {
    }

    public record NetWorth(long netWorthPaise, long assetsPaise, long liabilitiesPaise, long friendsOwePaise,
            List<AccountView> accounts, List<MonthPoint> history) {
    }

    public record AccountInput(String name, Kind kind, Long balancePaise) {
    }

    private record Typed(UUID accountId, long balancePaise, OffsetDateTime setAt) {
    }

    private record Paid(UUID accountId, long amountPaise, OffsetDateTime createdAt) {
    }

    private record Account(UUID id, String name, Kind kind, OffsetDateTime createdAt) {
    }

    private final JdbcTemplate jdbc;
    private final Clock clock;

    public NetWorthService(JdbcTemplate jdbc, Clock clock) {
        this.jdbc = jdbc;
        this.clock = clock;
    }

    @Override
    @Transactional(readOnly = true)
    public boolean owns(UUID userId, UUID accountId) {
        Integer count = jdbc.queryForObject("select count(*) from accounts where id = ? and user_id = ?", Integer.class,
                accountId, userId);
        return count != null && count > 0;
    }

    @Transactional(readOnly = true)
    public NetWorth netWorth(UUID userId) {
        List<Account> accounts = jdbc.query(
                "select id, name, kind, created_at from accounts where user_id = ? order by created_at",
                (rs, i) -> new Account(rs.getObject("id", UUID.class), rs.getString("name"),
                        Kind.valueOf(rs.getString("kind")), rs.getObject("created_at", OffsetDateTime.class)),
                userId);
        Map<UUID, List<Typed>> typed = new HashMap<>();
        jdbc.query("select account_id, balance_paise, set_at from account_balances where user_id = ? order by set_at",
                rs -> {
                    Typed t = new Typed(rs.getObject("account_id", UUID.class), rs.getLong("balance_paise"),
                            rs.getObject("set_at", OffsetDateTime.class));
                    typed.computeIfAbsent(t.accountId(), k -> new ArrayList<>()).add(t);
                }, userId);
        // The whole amount left the account, friends' shares included.
        Map<UUID, List<Paid>> paid = new HashMap<>();
        jdbc.query("""
                select e.account_id, e.created_at,
                       e.amount_paise + coalesce((select sum(s.amount_paise) from expense_shares s
                                                  where s.expense_id = e.id), 0) as paid
                from expenses e
                where e.user_id = ? and e.account_id is not null
                """, rs -> {
                    Paid p = new Paid(rs.getObject("account_id", UUID.class), rs.getLong("paid"),
                            rs.getObject("created_at", OffsetDateTime.class));
                    paid.computeIfAbsent(p.accountId(), k -> new ArrayList<>()).add(p);
                }, userId);
        Long owed = jdbc.queryForObject("""
                select coalesce(sum(greatest(owed, 0)), 0) from (
                    select coalesce((select sum(s.amount_paise) from expense_shares s where s.friend_id = f.id), 0)
                         - coalesce((select sum(p.amount_paise) from friend_payments p where p.friend_id = f.id), 0)
                           as owed
                    from friends f where f.user_id = ?) t
                """, Long.class, userId);
        long friendsOwe = owed == null ? 0 : owed;

        OffsetDateTime now = OffsetDateTime.now(clock);
        List<AccountView> views = new ArrayList<>();
        long assets = 0;
        long liabilities = 0;
        for (Account a : accounts) {
            List<Typed> history = typed.getOrDefault(a.id(), List.of());
            if (history.isEmpty()) {
                continue;
            }
            Typed last = history.get(history.size() - 1);
            long spent = spentBetween(paid.getOrDefault(a.id(), List.of()), last.setAt(), now);
            long balance = a.kind().liability() ? last.balancePaise() + spent : last.balancePaise() - spent;
            if (a.kind().liability()) {
                liabilities += balance;
            } else {
                assets += balance;
            }
            views.add(new AccountView(a.id(), a.name(), a.kind(), a.kind().liability(), balance, last.balancePaise(),
                    last.setAt().atZoneSameInstant(clock.getZone()).toLocalDate(), spent));
        }

        // Month by month, from the first account: each account as it stood at the end of that month.
        List<MonthPoint> points = new ArrayList<>();
        if (!accounts.isEmpty()) {
            YearMonth thisMonth = YearMonth.now(clock);
            YearMonth first = YearMonth.from(accounts.get(0).createdAt().atZoneSameInstant(clock.getZone()));
            YearMonth from = thisMonth.minusMonths(HISTORY_MONTHS - 1L);
            for (YearMonth m = first.isAfter(from) ? first : from; !m.isAfter(thisMonth); m = m.plusMonths(1)) {
                OffsetDateTime end = m.equals(thisMonth) ? now
                        : m.plusMonths(1).atDay(1).atStartOfDay(clock.getZone()).toOffsetDateTime();
                long total = friendsOweAt(m, thisMonth, friendsOwe);
                for (Account a : accounts) {
                    Typed at = null;
                    for (Typed t : typed.getOrDefault(a.id(), List.of())) {
                        if (!t.setAt().isAfter(end)) {
                            at = t;
                        }
                    }
                    if (at == null) {
                        continue;
                    }
                    long spent = spentBetween(paid.getOrDefault(a.id(), List.of()), at.setAt(), end);
                    total += a.kind().liability() ? -(at.balancePaise() + spent) : at.balancePaise() - spent;
                }
                points.add(new MonthPoint(m.toString(), total));
            }
        }
        return new NetWorth(assets + friendsOwe - liabilities, assets, liabilities, friendsOwe, views, points);
    }

    // What friends owe is only known for now, so it's counted in this month's point only.
    private static long friendsOweAt(YearMonth month, YearMonth thisMonth, long friendsOwe) {
        return month.equals(thisMonth) ? friendsOwe : 0;
    }

    private static long spentBetween(List<Paid> paid, OffsetDateTime after, OffsetDateTime until) {
        long total = 0;
        for (Paid p : paid) {
            if (p.createdAt().isAfter(after) && !p.createdAt().isAfter(until)) {
                total += p.amountPaise();
            }
        }
        return total;
    }

    @Transactional
    public AccountView create(UUID userId, AccountInput input) {
        String name = checkName(input.name());
        Kind kind = checkKind(input.kind());
        long balance = checkBalance(input.balancePaise());
        Integer count = jdbc.queryForObject("select count(*) from accounts where user_id = ?", Integer.class, userId);
        if (count != null && count >= MAX_ACCOUNTS) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, TOO_MANY);
        }
        UUID id;
        try {
            id = jdbc.queryForObject("insert into accounts (user_id, name, kind) values (?, ?, ?) returning id",
                    UUID.class, userId, name, kind.name());
        } catch (DuplicateKeyException e) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, DUPLICATE);
        }
        jdbc.update("insert into account_balances (user_id, account_id, balance_paise) values (?, ?, ?)", userId, id,
                balance);
        return find(userId, id);
    }

    /** Renames or changes the kind; a balance different from today's is typed in as a new one. */
    @Transactional
    public AccountView update(UUID userId, UUID id, AccountInput input) {
        String name = checkName(input.name());
        Kind kind = checkKind(input.kind());
        long balance = checkBalance(input.balancePaise());
        AccountView current = find(userId, id);
        try {
            jdbc.update("update accounts set name = ?, kind = ? where id = ? and user_id = ?", name, kind.name(), id,
                    userId);
        } catch (DuplicateKeyException e) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, DUPLICATE);
        }
        if (balance != current.balancePaise() || kind != current.kind()) {
            jdbc.update("insert into account_balances (user_id, account_id, balance_paise) values (?, ?, ?)", userId,
                    id, balance);
        }
        return find(userId, id);
    }

    /** Expenses paid from it stay, without the account. */
    @Transactional
    public void delete(UUID userId, UUID id) {
        if (jdbc.update("delete from accounts where id = ? and user_id = ?", id, userId) == 0) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND);
        }
    }

    private AccountView find(UUID userId, UUID id) {
        return netWorth(userId).accounts().stream().filter(a -> a.id().equals(id)).findFirst()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND));
    }

    private static String checkName(String raw) {
        String name = raw == null ? "" : raw.strip().replaceAll("\\s+", " ");
        if (name.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, NAME_REQUIRED);
        }
        if (name.length() > 50) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, NAME_LENGTH);
        }
        return name;
    }

    private static Kind checkKind(Kind kind) {
        if (kind == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, KIND_REQUIRED);
        }
        return kind;
    }

    private static long checkBalance(Long balance) {
        if (balance == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, BALANCE_REQUIRED);
        }
        if (Math.abs(balance) > MAX_BALANCE) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, BALANCE_RANGE);
        }
        return balance;
    }
}
