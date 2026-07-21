-- 005_recipe_guards.sql
--
-- Validation scaffolding that lets the canonical recipes in
-- queries/ abort atomically without relying on RAISE() (which only
-- works inside triggers) or on a host-provided SQL function.
--
-- The mechanism:
--
--   recipe_check must_succeed INTEGER CHECK (must_succeed = 1)
--
-- Each recipe does its UPDATE/INSERT and then runs:
--
--   INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
--   VALUES ('recipe-name', (SELECT changes()));
--
-- If the prior UPDATE/INSERT affected 0 rows, must_succeed = 0,
-- which violates the CHECK constraint and atomically rolls back the
-- entire transaction. The recipe therefore cannot silently succeed
-- on a stale expected_version, on a missing prerequisite row, or on
-- any other case where the WHERE clause matched zero rows.
--
-- The sentinel is process-wide: one row per recipe name, overwritten
-- on each invocation.
--
-- The triggers from 003_triggers.sql still apply on top. The sentinel
-- only catches "0 rows affected" — it does not replace the existing
-- transition-table guards, terminal-immutability guards, foreign-key
-- checks, or contract-immutability guards.

CREATE TABLE recipe_check (
    recipe        TEXT PRIMARY KEY,
    must_succeed  INTEGER NOT NULL CHECK (must_succeed = 1)
);

-- Record that the guards were installed as schema version 5.
INSERT INTO schema_migrations (version, applied_at)
VALUES (5, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));