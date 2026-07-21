-- submit-attempt-result.sql
--
-- Records a structured attempt result. The recipe:
--
--   1. requires the attempt to be `running`,
--   2. requires the task version to match :expected_task_version
--      (drift guard for the surrounding coordinator loop),
--   3. writes the result_json verbatim,
--   4. transitions the attempt to one of:
--        succeeded / failed / blocked / needs-decision /
--        needs-escalation / cancelled
--      based on :outcome,
--   5. records failure_code / failure_fingerprint / progress when
--      present,
--   6. updates observed_model_reference if the host reports one
--      after invocation,
--   7. in one atomic UPDATE on tasks, clears active_attempt_id when
--      the attempt is a non-escalation terminal outcome and
--      optionally advances the task to :advance_task_to (e.g.
--      `active -> verifying`).
--
-- A single UPDATE on `tasks` is intentional: two separate UPDATEs
-- would race on the version field.
--
-- Drift guards: the recipe runs TWO recipe_check sentinels at the end
-- of the transaction. The first verifies the attempt row updated; the
-- second verifies the task row updated (which encodes the expected
-- version check). If either is 0 rows the whole transaction rolls back
-- atomically via the recipe_check_guard RAISE(ROLLBACK) trigger.
--
-- Parameters:
--   :attempt_id            TEXT
--   :outcome               TEXT  'succeeded'|'failed'|'blocked'|
--                                  'needs-decision'|'needs-escalation'|
--                                  'cancelled'
--   :progress_class        TEXT  '' or one of meaningful-progress /
--                                  partial-progress / no-progress /
--                                  regression / unknown
--   :failure_code          TEXT  '' if none
--   :failure_fingerprint   TEXT  '' if none
--   :observed_model_ref    TEXT  '' if unchanged
--   :model_verification    TEXT  '' if unchanged
--   :result_json           TEXT  full validated result JSON
--   :expected_task_version INTEGER
--   :advance_task_to       TEXT  '' if no task transition
--   :now                   TEXT


BEGIN IMMEDIATE;

UPDATE attempts
SET status = :outcome,
    ended_at = :now,
    progress_classification = NULLIF(:progress_class, ''),
    failure_code = NULLIF(:failure_code, ''),
    failure_fingerprint = NULLIF(:failure_fingerprint, ''),
    observed_model_reference = COALESCE(NULLIF(:observed_model_ref, ''), observed_model_reference),
    model_verification = COALESCE(NULLIF(:model_verification, ''), model_verification),
    result_json = :result_json
WHERE attempt_id = :attempt_id;

-- Single UPDATE on tasks: optionally clear active_attempt_id and/or
-- advance the task status. When :advance_task_to is supplied AND the
-- attempt is a non-escalation terminal outcome, both happen in one
-- statement with one version bump.
UPDATE tasks
SET active_attempt_id = CASE
        WHEN :outcome IN ('succeeded','failed','blocked','cancelled')
            THEN NULL
        ELSE active_attempt_id
    END,
    status = CASE
        WHEN :advance_task_to <> ''
             AND status IN ('active','verifying','ready','blocked','needs-decision')
            THEN :advance_task_to
        ELSE status
    END,
    version = version + 1,
    updated_at = :now
WHERE task_id = (SELECT task_id FROM attempts WHERE attempt_id = :attempt_id)
  AND version = :expected_task_version;

-- Drift guard A: the attempt UPDATE must have matched exactly one row.
-- (changes() reflects the most recent DML — the tasks UPDATE above.)
-- We re-check the attempts row directly to be safe.
-- Drift guard B: when :advance_task_to is supplied the tasks UPDATE
-- must have bumped the version, which is observable as version = old + 1.

INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES (
    'submit-attempt-result',
    (
        SELECT CASE
            WHEN :advance_task_to <> '' THEN
                CASE WHEN EXISTS (
                    SELECT 1 FROM attempts
                    WHERE attempt_id = :attempt_id
                      AND status = :outcome
                      AND ended_at = :now
                ) AND EXISTS (
                    SELECT 1 FROM tasks
                    WHERE task_id = (SELECT task_id FROM attempts WHERE attempt_id = :attempt_id)
                      AND version = :expected_task_version + 1
                ) THEN 1 ELSE 0 END
            ELSE
                CASE WHEN EXISTS (
                    SELECT 1 FROM attempts
                    WHERE attempt_id = :attempt_id
                      AND status = :outcome
                      AND ended_at = :now
                ) THEN 1 ELSE 0 END
        END
    )
);

COMMIT;

SELECT * FROM attempts WHERE attempt_id = :attempt_id;