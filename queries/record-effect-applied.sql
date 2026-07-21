-- record-effect-applied.sql
--
-- Coordinator-only. Records the successful application of an effect.
-- Transitions `applying` -> `applied` and stamps `applied_at`.
-- The effect is now observable; the coordinator must call
-- `record-effect-observation.sql` afterwards to record verification.
--
-- Parameters:
--   :effect_id        TEXT
--   :applied_at_iso   TEXT
--   :observation_ref  TEXT  '' if the host has nothing extra to record
--   :now              TEXT


BEGIN IMMEDIATE;

UPDATE effects
SET status = 'applied',
    applied_at = :applied_at_iso,
    observation_json = COALESCE(NULLIF(:observation_ref, ''), observation_json)
WHERE effect_id = :effect_id AND status = 'applying';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('record-effect-applied', (SELECT changes()));

COMMIT;

SELECT * FROM effects WHERE effect_id = :effect_id;