-- Net worth: what you have (bank, cash, investments, gold...) minus what you owe (cards, loans).
-- Balances are typed in by hand; an expense can say which account it came out of, and then that
-- account's balance goes down by itself (a card's or loan's goes up) until the next balance is typed.
CREATE TABLE accounts (
    id             UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id        UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    name           TEXT        NOT NULL CHECK (char_length(name) BETWEEN 1 AND 50),
    kind           TEXT        NOT NULL CHECK (kind IN ('BANK', 'CASH', 'WALLET', 'INVESTMENT', 'GOLD', 'PROPERTY',
                                                        'OTHER_ASSET', 'CREDIT_CARD', 'LOAN', 'OTHER_LOAN')),
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX accounts_user_name_idx ON accounts (user_id, lower(name));

-- Each balance typed in, so the net worth line can go back in time. The latest one is the
-- account's balance as of set_at; expenses logged after set_at move it from there.
CREATE TABLE account_balances (
    id            UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id       UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    account_id    UUID        NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    balance_paise BIGINT      NOT NULL CHECK (balance_paise BETWEEN -100000000000 AND 100000000000),
    set_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX account_balances_account_idx ON account_balances (account_id, set_at DESC);

ALTER TABLE expenses ADD COLUMN account_id UUID REFERENCES accounts (id) ON DELETE SET NULL;

CREATE INDEX expenses_account_idx ON expenses (account_id, created_at) WHERE account_id IS NOT NULL;

-- RLS with no policies, like every other table, so Supabase's automatic API cannot expose them.
ALTER TABLE accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE account_balances ENABLE ROW LEVEL SECURITY;
