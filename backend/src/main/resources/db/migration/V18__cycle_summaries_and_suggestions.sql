-- The few-line summary of a finished pay cycle, kept so the AI is asked once per cycle. facts_hash
-- is a hash of the numbers the lines were written from: an expense added to that cycle later
-- changes the numbers, so the summary is written again.
CREATE TABLE cycle_summaries (
    user_id      UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    period_start DATE        NOT NULL,
    facts_hash   TEXT        NOT NULL CHECK (length(facts_hash) BETWEEN 1 AND 64),
    lines        TEXT        NOT NULL CHECK (length(lines) BETWEEN 1 AND 2000),
    used_ai      BOOLEAN     NOT NULL,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, period_start)
);

-- "Not a recurring payment": a suggested payment the person turned down, by its lower-cased
-- description, so it isn't suggested again.
CREATE TABLE recurring_suggestion_dismissals (
    user_id         UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    description_key TEXT        NOT NULL CHECK (length(description_key) BETWEEN 1 AND 200),
    dismissed_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, description_key)
);

-- RLS with no policies, like every other table, so Supabase's automatic API cannot expose them.
ALTER TABLE cycle_summaries ENABLE ROW LEVEL SECURITY;
ALTER TABLE recurring_suggestion_dismissals ENABLE ROW LEVEL SECURITY;
