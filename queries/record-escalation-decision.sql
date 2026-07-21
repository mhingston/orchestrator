-- record-escalation-decision.sql
--
-- Records the coordinator's decision on a pending escalation request
-- from a subagent. The recipe:
--
--   1. verifies the escalation is `pending`,
--   2. writes the decision into the escalation row,
--   3. when approved, updates the parent attempt's
--      requested_model_class to the new class (only when the
--      escalation type was `stronger-model` and the host will
--      honour it),
--   4. emits an event row.
--
-- The recipe does NOT itself create a new attempt. The coordinator's
-- `route-outcome` skill decides whether to retry (and uses
-- `start-attempt.sql` with `previous_attempt_id` set).
--
-- Parameters:
--   :escalation_id        TEXT
--   :decision             TEXT  'approved'|'modified'|'rejected'|'needs-operator'
--   :decision_json        TEXT
--   :new_model_class      TEXT  '' if not a model escalation
--   :attempt_id           TEXT  parent attempt (for routing)
--   :now                  TEXT


BEGIN IMMEDIATE;

UPDATE escalations
SET status = :decision,
    decision_json = :decision_json,
    decided_at = :now
WHERE escalation_id = :escalation_id
  AND status = 'pending';

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('record-escalation-decision', (SELECT changes()));

-- When approved and a new model class is supplied, update the parent
-- attempt so the *next* attempt (started via start-attempt.sql with
-- previous_attempt_id) inherits the escalation context. We do NOT
-- mutate the current attempt's status; it remains terminal.
UPDATE attempts
SET requested_model_class = :new_model_class
WHERE attempt_id = :attempt_id
  AND :decision = 'approved'
  AND :new_model_class <> '';

COMMIT;

SELECT * FROM escalations WHERE escalation_id = :escalation_id;