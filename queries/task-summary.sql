-- task-summary.sql
--
-- Convenience snapshot for the coordinator: current task state plus
-- the latest attempt, latest escalation, latest effect, and open
-- decision (if any). Used at the top of every coordinator turn so the
-- operator's report mirrors the database.
--
-- Parameters:
--   :task_id   TEXT


SELECT 'task' AS section, task_id, status, version, active_attempt_id,
       failure_detail, created_at, updated_at, completed_at
FROM tasks WHERE task_id = :task_id;

SELECT 'latest_attempt' AS section, attempt_id, attempt_number, status,
       progress_classification, failure_code,
       requested_model_class, observed_model_reference, model_verification
FROM latest_attempt_per_task WHERE task_id = :task_id;

SELECT 'pending_escalation' AS section, escalation_id, escalation_type,
       request_json, created_at
FROM pending_escalations WHERE task_id = :task_id;

SELECT 'open_decision' AS section, decision_id, decision_type, request_json
FROM open_decisions WHERE task_id = :task_id;

SELECT 'open_effects' AS section, effect_id, status, authority,
       proposal_hash, prepared_at, applied_at, observed_at
FROM open_effects WHERE task_id = :task_id;