-- reject-effect.sql
--
-- Coordinator-only. Transitions an effect from `proposed` to
-- `rejected`. Used when policy rejects the proposal (e.g.
-- unauthorised destructive effect).
--
-- Parameters:
--   :effect_id     TEXT
--   :reason_json   TEXT
--   :now           TEXT


BEGIN IMMEDIATE;

UPDATE effects
SET status = 'rejected',
    failure_detail = :reason_json
WHERE effect_id = :effect_id AND status = 'proposed';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('reject-effect', (SELECT changes()));

COMMIT;

SELECT * FROM effects WHERE effect_id = :effect_id;