package com.financetracker.friend;

import java.time.Clock;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;

import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.financetracker.expense.ExpenseRepository;
import com.financetracker.expense.ExpenseView;

/**
 * Split expenses with friends, the simple way: friends are names, not accounts. A split expense
 * keeps your share as its amount, so budgets and reports count only that; each friend's part is
 * what they owe you until they settle up.
 */
@Service
public class FriendService {

    public static final int MAX_FRIENDS = 100;
    public static final String NAME_REQUIRED = "Name is required";
    public static final String NAME_LENGTH = "Name must be at most 50 characters";
    public static final String DUPLICATE = "You already have a friend with that name";
    public static final String TOO_MANY = "That's the most friends you can add";
    public static final String NOT_FOUND = "Friend not found";
    public static final String EXPENSE_NOT_FOUND = "Expense not found";
    public static final String OWES = "Settle up first: they still owe you money";
    public static final String NOTHING_OWED = "Nothing to settle";
    public static final String SETTLE_RANGE = "Amount must be between ₹0.01 and what they owe";
    public static final String SHARE_RANGE = "Each share must be at least ₹0.01";
    public static final String SAME_FRIEND = "Each friend can be in a split once";
    public static final String YOUR_SHARE = "Leave some of it as your share: the shares add up to the whole amount";
    public static final String TOO_MANY_SHARES = "At most 20 friends in one split";

    /** A friend and what they owe you now. */
    public record FriendView(UUID id, String name, long owedPaise) {
    }

    /** One line of a friend's history: their share of an expense, or money they paid back. */
    public record Entry(String kind, LocalDate date, String description, long amountPaise, UUID expenseId) {
    }

    public record History(FriendView friend, List<Entry> entries) {
    }

    /** A friend's part of one expense. */
    public record Share(UUID friendId, String name, long amountPaise) {
    }

    /** An expense's split: the whole amount, your share and each friend's. */
    public record Split(UUID expenseId, long totalPaise, long yourPaise, List<Share> shares) {
    }

    public record ShareInput(UUID friendId, Long amountPaise) {
    }

    private final JdbcTemplate jdbc;
    private final ExpenseRepository expenses;
    private final Clock clock;

    public FriendService(JdbcTemplate jdbc, ExpenseRepository expenses, Clock clock) {
        this.jdbc = jdbc;
        this.expenses = expenses;
        this.clock = clock;
    }

    private static final String OWED = """
            coalesce((select sum(s.amount_paise) from expense_shares s where s.friend_id = f.id), 0)
            - coalesce((select sum(p.amount_paise) from friend_payments p where p.friend_id = f.id), 0)
            """;

    /** Everyone, those who owe the most first. */
    @Transactional(readOnly = true)
    public List<FriendView> list(UUID userId) {
        return jdbc.query("select f.id, f.name, " + OWED + " as owed from friends f where f.user_id = ?"
                        + " order by owed desc, lower(f.name)",
                (rs, i) -> new FriendView(rs.getObject("id", UUID.class), rs.getString("name"), rs.getLong("owed")),
                userId);
    }

    @Transactional
    public FriendView create(UUID userId, String rawName) {
        String name = rawName == null ? "" : rawName.strip().replaceAll("\\s+", " ");
        if (name.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, NAME_REQUIRED);
        }
        if (name.length() > 50) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, NAME_LENGTH);
        }
        Integer count = jdbc.queryForObject("select count(*) from friends where user_id = ?", Integer.class, userId);
        if (count != null && count >= MAX_FRIENDS) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, TOO_MANY);
        }
        try {
            UUID id = jdbc.queryForObject("insert into friends (user_id, name) values (?, ?) returning id", UUID.class,
                    userId, name);
            return new FriendView(id, name, 0);
        } catch (DuplicateKeyException e) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, DUPLICATE);
        }
    }

    /**
     * Only once they owe nothing (or are owed, when a shared expense was deleted after they paid);
     * their old shares and payments go with them, and the expenses keep your share.
     */
    @Transactional
    public void delete(UUID userId, UUID id) {
        FriendView friend = find(userId, id);
        if (friend.owedPaise() > 0) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, OWES);
        }
        jdbc.update("delete from friends where id = ? and user_id = ?", id, userId);
    }

    @Transactional(readOnly = true)
    public History history(UUID userId, UUID id) {
        FriendView friend = find(userId, id);
        List<Entry> entries = jdbc.query("""
                select 'SHARE' as kind, e.expense_date as day, e.description, s.amount_paise, e.id as expense_id,
                       e.created_at as at
                from expense_shares s join expenses e on e.id = s.expense_id
                where s.friend_id = ? and s.user_id = ?
                union all
                select 'PAID', p.paid_on, null, p.amount_paise, null, p.created_at
                from friend_payments p
                where p.friend_id = ? and p.user_id = ?
                order by day desc, at desc
                limit 200
                """,
                (rs, i) -> new Entry(rs.getString("kind"), rs.getObject("day", LocalDate.class),
                        rs.getString("description"), rs.getLong("amount_paise"),
                        rs.getObject("expense_id", UUID.class)),
                id, userId, id, userId);
        return new History(friend, entries);
    }

    /** They paid you back: all they owe when no amount is given. */
    @Transactional
    public FriendView settle(UUID userId, UUID id, Long amountPaise) {
        FriendView friend = findForUpdate(userId, id);
        if (friend.owedPaise() <= 0) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, NOTHING_OWED);
        }
        long amount = amountPaise == null ? friend.owedPaise() : amountPaise;
        if (amount < 1 || amount > friend.owedPaise()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, SETTLE_RANGE);
        }
        jdbc.update("insert into friend_payments (user_id, friend_id, amount_paise, paid_on) values (?, ?, ?, ?)",
                userId, id, amount, LocalDate.now(clock));
        return new FriendView(id, friend.name(), friend.owedPaise() - amount);
    }

    @Transactional(readOnly = true)
    public Split split(UUID userId, UUID expenseId) {
        Long amount = jdbc.query("select amount_paise from expenses where id = ? and user_id = ?",
                rs -> rs.next() ? rs.getLong(1) : null, expenseId, userId);
        if (amount == null) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, EXPENSE_NOT_FOUND);
        }
        List<Share> shares = shares(expenseId);
        long shared = shares.stream().mapToLong(Share::amountPaise).sum();
        return new Split(expenseId, amount + shared, amount, shares);
    }

    /**
     * Sets who shares an expense and how much: the whole amount (your share plus the old shares)
     * stays the same, your share becomes what's left. No shares un-splits it.
     */
    @Transactional
    public ExpenseView setSplit(UUID userId, UUID expenseId, List<ShareInput> input) {
        List<ShareInput> wanted = input == null ? List.of() : input;
        if (wanted.size() > 20) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, TOO_MANY_SHARES);
        }
        Long amount = jdbc.query("select amount_paise from expenses where id = ? and user_id = ? for update",
                rs -> rs.next() ? rs.getLong(1) : null, expenseId, userId);
        if (amount == null) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, EXPENSE_NOT_FOUND);
        }
        Long old = jdbc.queryForObject("select coalesce(sum(amount_paise), 0) from expense_shares where expense_id = ?",
                Long.class, expenseId);
        long total = amount + (old == null ? 0 : old);
        Set<UUID> seen = new HashSet<>();
        long shared = 0;
        for (ShareInput share : wanted) {
            if (share.friendId() == null) {
                throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND);
            }
            if (!seen.add(share.friendId())) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, SAME_FRIEND);
            }
            if (share.amountPaise() == null || share.amountPaise() < 1) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, SHARE_RANGE);
            }
            find(userId, share.friendId());
            shared += share.amountPaise();
        }
        if (total - shared < 1) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, YOUR_SHARE);
        }
        jdbc.update("delete from expense_shares where expense_id = ?", expenseId);
        for (ShareInput share : wanted) {
            jdbc.update("insert into expense_shares (user_id, expense_id, friend_id, amount_paise) values (?, ?, ?, ?)",
                    userId, expenseId, share.friendId(), share.amountPaise());
        }
        jdbc.update("update expenses set amount_paise = ? where id = ?", total - shared, expenseId);
        return expenses.findByIdAndUserId(expenseId, userId).map(ExpenseView::from)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, EXPENSE_NOT_FOUND));
    }

    private List<Share> shares(UUID expenseId) {
        return new ArrayList<>(jdbc.query("""
                select s.friend_id, f.name, s.amount_paise
                from expense_shares s join friends f on f.id = s.friend_id
                where s.expense_id = ?
                order by lower(f.name)
                """, (rs, i) -> new Share(rs.getObject("friend_id", UUID.class), rs.getString("name"),
                rs.getLong("amount_paise")), expenseId));
    }

    private FriendView find(UUID userId, UUID id) {
        return jdbc.query("select f.id, f.name, " + OWED + " as owed from friends f where f.id = ? and f.user_id = ?",
                        (rs, i) -> new FriendView(rs.getObject("id", UUID.class), rs.getString("name"),
                                rs.getLong("owed")),
                        id, userId)
                .stream().findFirst()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND));
    }

    // Locks the friend's row first, so two "Settle up" taps can't both pay back the same money.
    private FriendView findForUpdate(UUID userId, UUID id) {
        List<UUID> locked = jdbc.queryForList("select id from friends where id = ? and user_id = ? for update",
                UUID.class, id, userId);
        if (locked.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, NOT_FOUND);
        }
        return find(userId, id);
    }
}
