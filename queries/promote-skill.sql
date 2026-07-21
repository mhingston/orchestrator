-- promote-skill.sql
--
-- Coordinator-side, after the operator has resolved the linked decision
-- with `decision = 'promote'`. Transitions the skill from `proposed`
-- to `promoted`. The recipe refuses to run if the decision has not
-- resolved with the promotion choice — this is what makes promotion
-- operator-authorised rather than coordinator-autonomous.
--
-- Parameters:
--   :skill_id        TEXT
--   :decision_id     TEXT
--   :now             TEXT


BEGIN IMMEDIATE;

UPDATE skills
SET status = 'promoted',
    decided_at = :now
WHERE skill_id = :skill_id
  AND decision_id = :decision_id
  AND status = 'proposed'
  AND EXISTS (
      SELECT 1 FROM decisions
      WHERE decision_id = :decision_id
        AND status = 'resolved'
        AND json_extract(resolution_json, '$.decision') = 'promote'
  );

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('promote-skill', (SELECT changes()));

COMMIT;

SELECT skill_id, name, scope, status, decided_at FROM skills WHERE skill_id = :skill_id;