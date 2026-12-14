-- Notifications move from Web Push (browsers) to Firebase Cloud Messaging (the Android app).
-- The website stopped subscribing on 13 Dec 2026, so the old browser subscriptions are useless
-- and are dropped with their table. Settings and the send log stay as they are.
DROP TABLE push_subscriptions;

-- One row per app installation that allowed notifications. The token is the FCM registration
-- token for that installation and is unique: a shared phone moves to whoever signed in last.
CREATE TABLE push_devices (
    id            UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id       UUID        NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    token         TEXT        NOT NULL UNIQUE CHECK (length(token) BETWEEN 1 AND 4096),
    registered_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX push_devices_user_id_idx ON push_devices (user_id);

-- RLS with no policies, like every other table, so Supabase's automatic API cannot expose it.
ALTER TABLE push_devices ENABLE ROW LEVEL SECURITY;
