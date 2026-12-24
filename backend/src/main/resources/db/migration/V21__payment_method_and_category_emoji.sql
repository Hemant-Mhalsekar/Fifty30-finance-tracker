-- How an expense was paid (optional), and an emoji a person can give any category (optional).
ALTER TABLE expenses
    ADD COLUMN payment_method TEXT CHECK (payment_method IN ('UPI', 'CARD', 'CASH', 'BANK'));

-- An emoji can be several code points (skin tones, flags, joined emoji), so up to 16 characters.
ALTER TABLE categories
    ADD COLUMN emoji TEXT CHECK (emoji IS NULL OR char_length(emoji) BETWEEN 1 AND 16);
