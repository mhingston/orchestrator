-- observe-effect-after-reconciliation.sql
--
-- Coordinator-only. After the operator has resolved an uncertain
-- effect, the coordinator may transition
-- `reconciliation-required` -> `observed` with the operator's
-- observation recorded.
--
-- Parameters:
--   :effect_id          TEXT
--   :observation_json   TEXT
--   :now                TEXT


BEGIN IMMEDIATE;

UPDATE effects
SET status = 'observed',
    observed_at = :now,
    observation_json = :observation_json
WHERE effect_id = :effect_id AND status = 'reconciliation-required';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('observe-effect-after-reconciliation', (SELECT changes()));

COMMIT;

SELECT * FROM effects WHERE effect_id = :effect_id;