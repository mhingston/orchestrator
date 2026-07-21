-- 005_recipe_guards.sql
--
-- Validation scaffolding that lets the canonical recipes in
-- queries/ abort atomically without relying on a host-provided SQL
-- function.
--
-- The mechanism:
--
--   recipe_check must_succeed INTEGER CHECK (must_succeed = 1)
--   recipe_check_guard BEFORE INSERT trigger (RAISE(ROLLBACK, ...))
--
-- Each recipe does its UPDATE/INSERT and then runs:
--
--   INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
--   VALUES ('recipe-name', (SELECT changes()));
--
-- If the prior UPDATE/INSERT affected 0 rows, must_succeed = 0,
-- which trips the BEFORE INSERT trigger. The trigger calls
-- RAISE(ROLLBACK, ...), which aborts the current statement AND rolls
-- back the entire transaction atomically. The recipe therefore cannot
-- silently succeed on a stale expected_version, on a missing
-- prerequisite row, or on any other case where the WHERE clause
-- matched zero rows.
--
-- Why a trigger and not just the CHECK constraint?
-- A bare CHECK constraint on recipe_check.must_succeed aborts the
-- INSERT statement but does NOT roll back the surrounding
-- transaction — the prior UPDATEs persist. We need a trigger that
-- emits RAISE(ROLLBACK, ...) so SQLite rolls the whole transaction
-- back. The CHECK constraint is kept as defence-in-depth so the
-- sentinel row is never written with must_succeed = 0 even if a
-- future code path bypasses the trigger.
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

CREATE TRIGGER recipe_check_guard
BEFORE INSERT ON recipe_check
WHEN NEW.must_succeed != 1
BEGIN
    SELECT RAISE(ROLLBACK, 'recipe_check failed: ' || NEW.recipe
                       || ' (0 rows affected; expected_version was stale?)');
END;

-- Record that the guards were installed as schema version 5.
INSERT INTO schema_migrations (version, applied_at)
VALUES (5, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));