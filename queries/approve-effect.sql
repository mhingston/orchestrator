-- approve-effect.sql
--
-- Coordinator-only. Transitions an effect from `proposed` to
-- `approved`. The host must have already validated the proposal
-- against the task's effect_policy and (where required) recorded
-- operator approval in :approval_ref.
--
-- Parameters:
--   :effect_id     TEXT
--   :approval_ref  TEXT  '' if no operator approval was required
--   :now           TEXT


BEGIN IMMEDIATE;

UPDATE effects
SET status = 'approved'
WHERE effect_id = :effect_id AND status = 'proposed';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('approve-effect', (SELECT changes()));

COMMIT;

SELECT * FROM effects WHERE effect_id = :effect_id;