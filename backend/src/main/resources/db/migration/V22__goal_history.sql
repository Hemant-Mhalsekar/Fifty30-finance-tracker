-- What went into (or came out of) a saving goal and when: "₹5,000 put aside on 1 Jan".
-- START is what was already saved when the goal was made, ADD a "Put aside", EDIT a change made
-- by hand in the goal's form (it can be negative). Goes with the goal when it's deleted.
CREATE TABLE goal_contributions (
    id           UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    goal_id      UUID        NOT NULL REFERENCES saving_goals (id) ON DELETE CASCADE,
    amount_paise BIGINT      NOT NULL CHECK (amount_paise <> 0 AND amount_paise BETWEEN -10000000000 AND 10000000000),
    kind         TEXT        NOT NULL CHECK (kind IN ('START', 'ADD', 'EDIT')),
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX goal_contributions_goal_id_idx ON goal_contributions (goal_id, created_at DESC);

-- RLS with no policies, like every other table, so Supabase's automatic API cannot expose it.
ALTER TABLE goal_contributions ENABLE ROW LEVEL SECURITY;
