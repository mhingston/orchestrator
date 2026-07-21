-- 007_denial_reason.sql
--
-- Materialises plan §8's fourth required capability-delta field.
-- The original schema persisted requested / granted / denied sets on
-- attempts but never persisted the *reason* a capability was denied.
-- state-model.md and start-attempt.sql documented the column; this
-- migration adds it.
--
-- Format:
--   NULL             -- nothing was denied
--   JSON object      -- {denied_capability: reason}
--   where reason is a comma-joined subset of:
--     "not_in_root"  -- the capability is not in root_policy.capabilities
--     "not_in_task"  -- the capability is not in tasks.contract.permitted_capabilities
--
-- The column is intentionally permissive (TEXT) so the recipes remain
-- the source of truth for content. ALTER TABLE on an existing
-- database back-fills existing rows with NULL, which is correct.

ALTER TABLE attempts ADD COLUMN denial_reason TEXT;

INSERT INTO schema_migrations (version, applied_at)
VALUES (7, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
