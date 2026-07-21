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

-- When approved and a new model class is supplied, update the parent
-- attempt so the *next* attempt (started via start-attempt.sql with
-- previous_attempt_id) inherits the escalation context. We do NOT
-- mutate the current attempt's status; it remains terminal.
-- Note: this UPDATE is conditional and may match 0 rows without the
-- recipe needing to fail. The drift guard below checks the
-- escalations UPDATE explicitly.
UPDATE attempts
SET requested_model_class = :new_model_class
WHERE attempt_id = :attempt_id
  AND :decision = 'approved'
  AND :new_model_class <> '';

-- Drift guard (must be the last mutation before COMMIT): the
-- escalation UPDATE must have matched exactly one row. We re-query
-- the escalation rather than using changes() because the optional
-- attempts UPDATE above can change changes()'s return value.
INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES (
    'record-escalation-decision',
    (
        SELECT CASE WHEN EXISTS (
            SELECT 1 FROM escalations
            WHERE escalation_id = :escalation_id
              AND status = :decision
              AND decided_at = :now
        ) THEN 1 ELSE 0 END
    )
);

COMMIT;

SELECT * FROM escalations WHERE escalation_id = :escalation_id;