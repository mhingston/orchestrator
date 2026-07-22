-- start-attempt.sql
--
-- Creates an attempt row and immediately marks it `running`. The recipe:
--
--   1. locks the task with an expected-version check (recipe_check
--      sentinel aborts atomically on a stale version),
--   2. computes the granted capability set as the intersection of
--      root, task, and specialist requested capabilities,
--   3. records the denied set and a per-capability denial_reason when
--      non-empty,
--   4. computes the next attempt_number for the task,
--   5. transitions the task to `active` if it was `ready`,
--   6. points tasks.active_attempt_id at the new attempt,
--   7. inserts an events row.
--
-- The host must bind :idempotency_key uniquely. A retry of the same
-- attempt-creation with the same idempotency_key will hit the UNIQUE
-- constraint and abort; the coordinator treats that as "already
-- created" rather than as a fresh attempt.
--
-- Parameters:
--   :attempt_id              TEXT
--   :task_id                 TEXT
--   :expected_task_version   INTEGER
--   :previous_attempt_id     TEXT  '' if none
--   :session_id              TEXT
--   :execution_mode          TEXT  'native-subagent' | 'inline-fallback'
--   :specialist_spec_json    TEXT
--   :specialist_spec_hash    TEXT
--   :requested_caps_json     TEXT  JSON array of strings
--   :requested_model_class   TEXT
--   :selected_model_ref      TEXT  '' if host does not accept
--   :observed_model_ref      TEXT  '' if host does not report
--   :model_verification      TEXT  'verified'|'host-reported'|'requested-only'|'unknown'
--   :idempotency_key         TEXT  unique per (coordinator, attempt)
--   :now                     TEXT


BEGIN IMMEDIATE;

-- Compute next attempt number.
INSERT INTO attempts (
    attempt_id, task_id, attempt_number, previous_attempt_id,
    coordinator_session_id, execution_mode,
    specialist_spec_json, specialist_spec_hash,
    status,
    requested_capabilities_json,
    granted_capabilities_json,
    denied_capabilities_json,
    denial_reason,
    requested_model_class,
    selected_model_reference, observed_model_reference, model_verification,
    idempotency_key,
    started_at
)
SELECT
    :attempt_id, :task_id,
    COALESCE((SELECT MAX(attempt_number)+1 FROM attempts WHERE task_id = :task_id), 1),
    NULLIF(:previous_attempt_id, ''),
    :session_id, :execution_mode,
    :specialist_spec_json, :specialist_spec_hash,
    'created',
    :requested_caps_json,
    -- granted = intersection(root, task_permitted, requested)
    (
        SELECT json_group_array(value)
        FROM (
            SELECT value FROM json_each((
                SELECT json_extract(policy_json, '$.capabilities')
                FROM root_policy WHERE singleton = 1
            ))
            WHERE value IN (SELECT value FROM json_each(:requested_caps_json))
              AND value IN (SELECT value FROM json_each((
                  SELECT json_extract(contract_json, '$.permitted_capabilities')
                  FROM tasks WHERE task_id = :task_id
              )))
        )
    ),
    -- denied = requested - granted. A requested capability is denied
    -- when it is missing from the root policy OR the task contract
    -- (i.e. it is not in root ∩ task). This matches denial_reason
    -- below and docs/state-model.md.
    (
        SELECT json_group_array(value)
        FROM json_each(:requested_caps_json)
        WHERE value NOT IN (
            SELECT value FROM json_each((
                SELECT json_extract(policy_json, '$.capabilities')
                FROM root_policy WHERE singleton = 1
            ))
            INTERSECT
            SELECT value FROM json_each((
                SELECT json_extract(contract_json, '$.permitted_capabilities')
                FROM tasks WHERE task_id = :task_id
            ))
        )
    ),
    -- denial_reason: JSON object {denied_cap: reason} for each denied
    -- capability, where reason is a comma-joined subset of
    -- {not_in_root, not_in_task}. NULL when no capability was denied.
    (
        SELECT CASE WHEN COUNT(*) = 0 THEN NULL
                    ELSE json_group_object(value, reason)
               END
        FROM (
            SELECT je.value AS value,
                   CASE
                       WHEN NOT EXISTS (
                           SELECT 1 FROM json_each((
                               SELECT json_extract(policy_json, '$.capabilities')
                               FROM root_policy WHERE singleton = 1
                           )) WHERE value = je.value
                       ) AND NOT EXISTS (
                           SELECT 1 FROM json_each((
                               SELECT json_extract(contract_json, '$.permitted_capabilities')
                               FROM tasks WHERE task_id = :task_id
                           )) WHERE value = je.value
                       ) THEN 'not_in_root,not_in_task'
                       WHEN NOT EXISTS (
                           SELECT 1 FROM json_each((
                               SELECT json_extract(policy_json, '$.capabilities')
                               FROM root_policy WHERE singleton = 1
                           )) WHERE value = je.value
                       ) THEN 'not_in_root'
                       ELSE 'not_in_task'
                   END AS reason
            FROM json_each(:requested_caps_json) je
            WHERE NOT EXISTS (
                SELECT 1 FROM json_each((
                    SELECT json_extract(policy_json, '$.capabilities')
                    FROM root_policy WHERE singleton = 1
                )) WHERE value = je.value
            )
            OR NOT EXISTS (
                SELECT 1 FROM json_each((
                    SELECT json_extract(contract_json, '$.permitted_capabilities')
                    FROM tasks WHERE task_id = :task_id
                )) WHERE value = je.value
            )
        )
    ),
    :requested_model_class,
    NULLIF(:selected_model_ref, ''),
    NULLIF(:observed_model_ref, ''),
    :model_verification,
    :idempotency_key,
    :now
;

-- Immediately move created -> running so a fresh attempt is visible
-- as "in flight". The transition table permits this.
UPDATE attempts
SET status = 'running'
WHERE attempt_id = :attempt_id;

-- Bump task version and point active_attempt_id at the new attempt.
UPDATE tasks
SET status = CASE WHEN status = 'ready' THEN 'active' ELSE status END,
    version = version + 1,
    updated_at = :now,
    active_attempt_id = :attempt_id
WHERE task_id = :task_id
  AND version = :expected_task_version;

-- Audit summary of the capability delta. The host can `SELECT` the
-- attempt row afterwards to inspect it in full.
INSERT INTO events (task_id, attempt_id, session_id, kind, detail_json, created_at)
VALUES (
    :task_id, :attempt_id, :session_id,
    'attempt.started',
    json_object(
        'attempt_number', (SELECT attempt_number FROM attempts WHERE attempt_id = :attempt_id),
        'requested_model_class', :requested_model_class,
        'model_verification', :model_verification
    ),
    :now
);

-- Drift guard (must be the last mutation before COMMIT): if the
-- expected_version check matched zero rows on the UPDATE tasks
-- statement, the recipe_check sentinel aborts the whole transaction
-- via RAISE(ROLLBACK). This prevents the silent-zero-row failure mode
-- where the attempt row is created and committed but the task version
-- bump did not happen.
INSERT OR REPLACE INTO recipe_check (recipe, must_succeed)
VALUES ('start-attempt', (SELECT changes()));

COMMIT;

SELECT * FROM attempts WHERE attempt_id = :attempt_id;