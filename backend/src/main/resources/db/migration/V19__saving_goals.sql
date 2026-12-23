-- Saving goals ("Goa trip, ₹40,000 by May"): what to put aside each pay cycle is worked out from
-- these on every read, so nothing here goes stale. saved_paise is what the person has put aside
-- so far, kept by hand (it isn't taken from expenses).
CREATE TABLE saving_goals (
    id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id      UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    name         TEXT        NOT NULL CHECK (length(name) BETWEEN 1 AND 60),
    target_paise BIGINT      NOT NULL CHECK (target_paise BETWEEN 1 AND 10000000000),
    saved_paise  BIGINT      NOT NULL DEFAULT 0 CHECK (saved_paise BETWEEN 0 AND 10000000000),
    target_date  DATE        NOT NULL,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX saving_goals_user_id_idx ON saving_goals (user_id);

-- RLS with no policies, like every other table, so Supabase's automatic API cannot expose it.
ALTER TABLE saving_goals ENABLE ROW LEVEL SECURITY;
