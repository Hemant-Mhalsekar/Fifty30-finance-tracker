-- An optional limit per pay cycle for one category ("Dining ₹3,000"), alerted at 80% and 100%
-- like the needs and wants plans. Null: no limit.
ALTER TABLE categories
    ADD COLUMN limit_paise BIGINT CHECK (limit_paise BETWEEN 100 AND 10000000000);
