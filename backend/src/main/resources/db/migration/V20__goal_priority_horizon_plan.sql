-- Saving goals get a priority (the savings plan goes to high-priority goals first), a term the
-- person chose (null: worked out from the date, within a year is short term), and what they plan
-- to put aside each cycle (optional; with it, the date can be worked out instead of chosen).
ALTER TABLE saving_goals
    ADD COLUMN priority      TEXT   NOT NULL DEFAULT 'MEDIUM' CHECK (priority IN ('HIGH', 'MEDIUM', 'LOW')),
    ADD COLUMN horizon       TEXT   CHECK (horizon IN ('SHORT', 'LONG')),
    ADD COLUMN planned_paise BIGINT CHECK (planned_paise BETWEEN 1 AND 10000000000);
