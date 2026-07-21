-- tests/e2e-failure.sql
--
-- Failure and recovery flow (Section 26, "Required first demonstration —
-- Failure path"). Demonstrates:
--
--   1. Child requests frontier model.
--   2. Task ceiling is strong-reasoning.
--   3. Coordinator records rejected escalation.
--   4. Coordinator retries with stronger-model request within ceiling,
--      which the host also cannot honour; task fails.
--   5. Attempt limit reached.
--   6. Task moves to needs-decision.
--   7. No further child is invoked.
--   8. Operator decision is recorded.
--   9. State survives restart (close DB, reopen, history intact).
--
-- Run with:
--   rm -f /tmp/orch_fail.db
--   sqlite3 /tmp/orch_fail.db < schema/001_initial.sql
--   sqlite3 /tmp/orch_fail.db < schema/002_views.sql
--   sqlite3 /tmp/orch_fail.db < schema/003_triggers.sql
--   sqlite3 /tmp/orch_fail.db < schema/004_seed_transitions.sql
--   sqlite3 /tmp/orch_fail.db < schema/005_recipe_guards.sql
--   sqlite3 /tmp/orch_fail.db < tests/e2e-failure.sql

-- ============================================================================
-- Setup
-- ============================================================================
.parameter init
.parameter set :policy_json '{"capabilities":["context.read","agent.delegate","effect.propose","effect.apply","result.submit","task.complete","decision.request","model.escalation.request","capability.escalation.request","skill.propose","skill.promote"],"model_ceiling":"strong-reasoning"}'
.parameter set :now '2026-07-21T16:00:00Z'
.read queries/bootstrap-root-policy.sql

.parameter init
.parameter set :session_id 'session-fail'
.parameter set :detail_json '{"purpose":"e2e-failure"}'
.parameter set :now '2026-07-21T16:00:01Z'
.read queries/start-coordinator-session.sql

.parameter init
.parameter set :task_id 'task-fail'
.parameter set :objective 'demonstrate the failure path'
.parameter set :contract_json '{"schema_version":"1","objective":"demonstrate failure path","acceptance_criteria":["task fails cleanly"],"permitted_capabilities":["context.read","effect.propose","result.submit","decision.request","model.escalation.request"],"model_policy":{"initial_class":"standard","ceiling_class":"strong-reasoning","max_escalations":2},"retry_policy":{"max_attempts":3,"max_consecutive_no_progress":2,"max_same_failure_repetitions":2,"max_repair_attempts":2},"verification_policy":{"required":false},"effect_policy":{"effects_allowed":false},"completion_authority":"coordinator"}'
.parameter set :contract_hash 'sha256:fail-contract'
.parameter set :parent_task_id ''
.parameter set :now '2026-07-21T16:00:02Z'
.read queries/create-task.sql

.parameter init
.parameter set :task_id 'task-fail'
.parameter set :expected_ver 1
.parameter set :now '2026-07-21T16:00:03Z'
.read queries/activate-task.sql

-- ============================================================================
-- Attempt 1: child requests frontier model (above ceiling).
-- Coordinator records the rejection.
-- ============================================================================
.parameter init
.parameter set :attempt_id 'attempt-fail-1'
.parameter set :task_id 'task-fail'
.parameter set :expected_task_version 2
.parameter set :previous_attempt_id ''
.parameter set :session_id 'session-fail'
.parameter set :execution_mode 'native-subagent'
.parameter set :specialist_spec_json '{"archetype":"implementer"}'
.parameter set :specialist_spec_hash 'sha256:spec-fail-1'
.parameter set :requested_caps_json '["context.read","result.submit"]'
.parameter set :requested_model_class 'standard'
.parameter set :selected_model_ref ''
.parameter set :observed_model_ref ''
.parameter set :model_verification 'requested-only'
.parameter set :idempotency_key 'idem-fail-1'
.parameter set :now '2026-07-21T16:00:04Z'
.read queries/start-attempt.sql

-- Child opens an escalation asking for frontier (above ceiling).
.parameter init
.parameter set :escalation_id 'esc-fail-1'
.parameter set :task_id 'task-fail'
.parameter set :attempt_id 'attempt-fail-1'
.parameter set :escalation_type 'stronger-model'
.parameter set :request_json '{"model_class":"frontier","reason":"needs deep reasoning"}'
.parameter set :now '2026-07-21T16:00:05Z'
.read queries/open-escalation.sql

-- Coordinator decides: rejected (above root and task ceiling).
.parameter init
.parameter set :escalation_id 'esc-fail-1'
.parameter set :decision 'rejected'
.parameter set :decision_json '{"reason":"above task and root ceiling","root_ceiling":"strong-reasoning","task_ceiling":"strong-reasoning","requested":"frontier"}'
.parameter set :new_model_class ''
.parameter set :attempt_id 'attempt-fail-1'
.parameter set :now '2026-07-21T16:00:06Z'
.read queries/record-escalation-decision.sql

-- Attempt fails with permanent code; no retry path.
.parameter init
.parameter set :attempt_id 'attempt-fail-1'
.parameter set :outcome 'failed'
.parameter set :progress_class 'no-progress'
.parameter set :failure_code 'model-policy-violation'
.parameter set :failure_fingerprint 'fp-ceiling-rejection-1'
.parameter set :observed_model_ref ''
.parameter set :model_verification 'requested-only'
.parameter set :result_json '{"outcome":"failed","summary":"above-ceiling model request rejected"}'
.parameter set :expected_task_version 3
.parameter set :advance_task_to ''
.parameter set :now '2026-07-21T16:00:07Z'
.read queries/submit-attempt-result.sql

-- ============================================================================
-- Attempt 2: child retries with strong-reasoning (within ceiling) but host
-- cannot honour. Result reports unsupported-by-host. Coordinator records
-- another failed attempt.
-- ============================================================================
.parameter init
.parameter set :attempt_id 'attempt-fail-2'
.parameter set :task_id 'task-fail'
.parameter set :expected_task_version 4
.parameter set :previous_attempt_id 'attempt-fail-1'
.parameter set :session_id 'session-fail'
.parameter set :execution_mode 'native-subagent'
.parameter set :specialist_spec_json '{"archetype":"implementer"}'
.parameter set :specialist_spec_hash 'sha256:spec-fail-2'
.parameter set :requested_caps_json '["context.read","result.submit"]'
.parameter set :requested_model_class 'strong-reasoning'
.parameter set :selected_model_ref ''
.parameter set :observed_model_ref ''
.parameter set :model_verification 'requested-only'
.parameter set :idempotency_key 'idem-fail-2'
.parameter set :now '2026-07-21T16:00:08Z'
.read queries/start-attempt.sql

-- Host reports unsupported-by-host; coordinator records failure.
.parameter init
.parameter set :attempt_id 'attempt-fail-2'
.parameter set :outcome 'failed'
.parameter set :progress_class 'no-progress'
.parameter set :failure_code 'unsupported-by-host'
.parameter set :failure_fingerprint 'fp-host-unavailable'
.parameter set :observed_model_ref ''
.parameter set :model_verification 'requested-only'
.parameter set :result_json '{"outcome":"failed","summary":"host cannot select strong-reasoning"}'
.parameter set :expected_task_version 5
.parameter set :advance_task_to ''
.parameter set :now '2026-07-21T16:00:09Z'
.read queries/submit-attempt-result.sql

-- ============================================================================
-- Attempt 3: third attempt under max_attempts=3. Coordinator records a
-- failed result with the same fingerprint as attempt 2 — this hits
-- max_same_failure_repetitions=2. The route-outcome skill would normally
-- detect this; here we simulate by failing the task to needs-decision.
-- ============================================================================
.parameter init
.parameter set :attempt_id 'attempt-fail-3'
.parameter set :task_id 'task-fail'
.parameter set :expected_task_version 6
.parameter set :previous_attempt_id 'attempt-fail-2'
.parameter set :session_id 'session-fail'
.parameter set :execution_mode 'native-subagent'
.parameter set :specialist_spec_json '{"archetype":"implementer"}'
.parameter set :specialist_spec_hash 'sha256:spec-fail-3'
.parameter set :requested_caps_json '["context.read","result.submit"]'
.parameter set :requested_model_class 'strong-reasoning'
.parameter set :selected_model_ref ''
.parameter set :observed_model_ref ''
.parameter set :model_verification 'requested-only'
.parameter set :idempotency_key 'idem-fail-3'
.parameter set :now '2026-07-21T16:00:10Z'
.read queries/start-attempt.sql

.parameter init
.parameter set :attempt_id 'attempt-fail-3'
.parameter set :outcome 'failed'
.parameter set :progress_class 'no-progress'
.parameter set :failure_code 'unsupported-by-host'
.parameter set :failure_fingerprint 'fp-host-unavailable'
.parameter set :observed_model_ref ''
.parameter set :model_verification 'requested-only'
.parameter set :result_json '{"outcome":"failed","summary":"repeated fingerprint, budget exhausted"}'
.parameter set :expected_task_version 7
.parameter set :advance_task_to ''
.parameter set :now '2026-07-21T16:00:11Z'
.read queries/submit-attempt-result.sql

-- ============================================================================
-- Attempt budget reached. Transition the task to needs-decision. No
-- further child is invoked.
-- ============================================================================
.parameter init
.parameter set :task_id 'task-fail'
.parameter set :expected_ver 8
.parameter set :reason_json '{"reason":"attempt budget exhausted","final_attempt":"attempt-fail-3","final_failure_code":"unsupported-by-host","options":["wait-for-frontier","give-up","narrow-scope"]}'
.parameter set :now '2026-07-21T16:00:12Z'
.read queries/task-needs-decision.sql

-- ============================================================================
-- Operator decision is recorded.
-- ============================================================================
.parameter init
.parameter set :decision_id 'dec-1'
.parameter set :task_id 'task-fail'
.parameter set :attempt_id 'attempt-fail-3'
.parameter set :decision_type 'choose-strategy'
.parameter set :request_json '{"question":"frontier model unavailable. retry with smaller scope, give up, or wait?"}'
.parameter set :now '2026-07-21T16:00:13Z'
.read queries/open-decision.sql

-- ============================================================================
-- Simulate coordinator restart. Close session, then start a new session.
-- The new session must mark the old one interrupted, the running attempt
-- (if any) interrupted, and reconcile any applying effects. Since this
-- task is in needs-decision, the new session surfaces it via the open
-- decisions list.
-- ============================================================================
-- (We do not call end-coordinator-session here because the task is in
-- needs-decision and we want to keep the session open across the
-- simulated restart.)
--
-- Simulate restart by opening a new session while the previous one is
-- still active. start-coordinator-session.sql marks the prior session
-- interrupted as a side effect.

.parameter init
.parameter set :session_id 'session-restart'
.parameter set :detail_json '{"purpose":"restart simulation"}'
.parameter set :now '2026-07-21T16:00:14Z'
.read queries/start-coordinator-session.sql

-- ============================================================================
-- Operator resolves the decision (give up → transition to failed).
-- ============================================================================
.parameter init
.parameter set :decision_id 'dec-1'
.parameter set :resolution_json '{"answer":"give up on this task"}'
.parameter set :advance_task_to 'failed'
.parameter set :expected_task_ver 9
.parameter set :now '2026-07-21T16:00:15Z'
.read queries/resolve-decision.sql

-- ============================================================================
-- Final assertions: task ends in failed, decision resolved, no further
-- attempts, history reconstructable from SQLite.
-- ============================================================================
SELECT 'final_state' AS section, task_id, status, version, failure_detail
FROM tasks WHERE task_id = 'task-fail';

SELECT 'attempts' AS section, attempt_id, attempt_number, status,
       failure_code, failure_fingerprint
FROM attempts WHERE task_id = 'task-fail'
ORDER BY attempt_number;

SELECT 'escalations' AS section, escalation_id, escalation_type, status
FROM escalations WHERE task_id = 'task-fail';

SELECT 'decisions' AS section, decision_id, decision_type, status
FROM decisions WHERE task_id = 'task-fail';

SELECT 'sessions' AS section, session_id, status
FROM coordinator_sessions ORDER BY started_at;

SELECT 'event_count' AS section, COUNT(*) AS n
FROM events WHERE task_id = 'task-fail';

-- Reconstruct full task history (proof that the database alone is
-- sufficient to rebuild orchestration state).
.parameter init
.parameter set :task_id 'task-fail'
.read queries/task-history.sql