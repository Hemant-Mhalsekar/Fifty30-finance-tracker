-- Split expenses, the simple way: friends don't use Fifty30, they're just names. A split expense
-- keeps only your share as its amount (so budgets and reports count only that); each friend's part
-- is a share row, which they owe you. Settling up records what a friend paid back.
CREATE TABLE friends (
    id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id    UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    name       TEXT        NOT NULL CHECK (char_length(name) BETWEEN 1 AND 50),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX friends_user_name_idx ON friends (user_id, lower(name));

-- A friend's part of one expense. Goes with the expense when it's deleted.
CREATE TABLE expense_shares (
    id           UUID   PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id      UUID   NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    expense_id   UUID   NOT NULL REFERENCES expenses (id) ON DELETE CASCADE,
    friend_id    UUID   NOT NULL REFERENCES friends (id) ON DELETE CASCADE,
    amount_paise BIGINT NOT NULL CHECK (amount_paise BETWEEN 1 AND 10000000000),
    UNIQUE (expense_id, friend_id)
);

CREATE INDEX expense_shares_friend_idx ON expense_shares (friend_id);

-- Money a friend paid back ("Settle up").
CREATE TABLE friend_payments (
    id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id      UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    friend_id    UUID        NOT NULL REFERENCES friends (id) ON DELETE CASCADE,
    amount_paise BIGINT      NOT NULL CHECK (amount_paise BETWEEN 1 AND 10000000000),
    paid_on      DATE        NOT NULL,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX friend_payments_friend_idx ON friend_payments (friend_id, paid_on DESC);

-- RLS with no policies, like every other table, so Supabase's automatic API cannot expose them.
ALTER TABLE friends ENABLE ROW LEVEL SECURITY;
ALTER TABLE expense_shares ENABLE ROW LEVEL SECURITY;
ALTER TABLE friend_payments ENABLE ROW LEVEL SECURITY;
