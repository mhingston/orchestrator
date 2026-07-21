-- record-effect-failed.sql
--
-- Coordinator-only. Records that an effect failed during application
-- OR during reconciliation. Transitions `applying` -> `failed`, or
-- `reconciliation-required` -> `failed`. The coordinator must NOT
-- retry automatically; the next session surfaces the row.
--
-- Parameters:
--   :effect_id     TEXT
--   :failure_json  TEXT
--   :now           TEXT


BEGIN IMMEDIATE;

UPDATE effects
SET status = 'failed',
    failure_detail = :failure_json
WHERE effect_id = :effect_id
  AND status IN ('applying','reconciliation-required');

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('record-effect-failed', (SELECT changes()));

COMMIT;

SELECT * FROM effects WHERE effect_id = :effect_id;