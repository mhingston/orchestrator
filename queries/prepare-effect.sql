-- prepare-effect.sql
--
-- Coordinator-only. Transitions an effect from `approved` to
-- `applying` and records `prepared_at`. After this commit the
-- coordinator applies the effect using its own mutation tools.
-- A crash between this commit and `record-effect-applied.sql`
-- leaves the effect in `applying`; the next startup moves it to
-- `reconciliation-required`.
--
-- Parameters:
--   :effect_id     TEXT
--   :now           TEXT


BEGIN IMMEDIATE;

UPDATE effects
SET status = 'applying',
    prepared_at = :now
WHERE effect_id = :effect_id AND status = 'approved';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('prepare-effect', (SELECT changes()));

COMMIT;

SELECT * FROM effects WHERE effect_id = :effect_id;