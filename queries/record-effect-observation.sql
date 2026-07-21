-- record-effect-observation.sql
--
-- Coordinator-only. Records the post-application observation after
-- the coordinator (and possibly a reviewer) have inspected the
-- effect. Transitions `applied` -> `observed`.
--
-- Parameters:
--   :effect_id          TEXT
--   :observation_json   TEXT  structured observation
--   :now                TEXT


BEGIN IMMEDIATE;

UPDATE effects
SET status = 'observed',
    observed_at = :now,
    observation_json = :observation_json
WHERE effect_id = :effect_id AND status = 'applied';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('record-effect-observation', (SELECT changes()));

COMMIT;

SELECT * FROM effects WHERE effect_id = :effect_id;