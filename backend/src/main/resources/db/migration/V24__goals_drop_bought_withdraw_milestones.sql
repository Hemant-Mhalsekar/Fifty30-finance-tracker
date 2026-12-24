-- Goals can be dropped (kept with their history, restorable) or marked bought (Completed, with
-- the date), money can be taken out of one again, and reaching 25/50/75/100% can notify.
ALTER TABLE saving_goals
    ADD COLUMN dropped_at   TIMESTAMPTZ,
    ADD COLUMN completed_at TIMESTAMPTZ;

-- WITHDRAW joins START, ADD and EDIT. The old check is found by what it checks, whatever its name.
DO $$
DECLARE c TEXT;
BEGIN
    FOR c IN SELECT conname FROM pg_constraint
             WHERE conrelid = 'goal_contributions'::regclass AND contype = 'c'
               AND pg_get_constraintdef(oid) LIKE '%kind%'
    LOOP
        EXECUTE format('ALTER TABLE goal_contributions DROP CONSTRAINT %I', c);
    END LOOP;
END $$;
ALTER TABLE goal_contributions
    ADD CONSTRAINT goal_contributions_kind_check CHECK (kind IN ('START', 'ADD', 'EDIT', 'WITHDRAW'));

ALTER TABLE notification_settings
    ADD COLUMN goal_milestones BOOLEAN NOT NULL DEFAULT true;
