-- record-effect-needs-decision.sql
--
-- Coordinator-only. Marks a `reconciliation-required` effect as
-- needing an operator decision. The effect row becomes a question
-- the operator must resolve.
--
-- Parameters:
--   :effect_id     TEXT
--   :question_json TEXT
--   :now           TEXT


BEGIN IMMEDIATE;

UPDATE effects
SET status = 'needs-decision'
WHERE effect_id = :effect_id AND status = 'reconciliation-required';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('record-effect-needs-decision', (SELECT changes()));

COMMIT;

SELECT * FROM effects WHERE effect_id = :effect_id;