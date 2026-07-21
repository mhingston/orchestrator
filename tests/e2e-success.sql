-- tests/e2e-success.sql
--
-- End-to-end vertical flow (success path) from the implementation plan.
-- Section 26, "Required first demonstration — Success path".
--
-- This script runs the canonical SQL recipes against a fresh database
-- to prove the success path works without any host-side scripting.
-- Parameter bindings live inline so the file is self-contained;
-- the canonical recipes under queries/ do not include bindings.
--
-- To run:
--   rm -f /tmp/orch_e2e.db
--   sqlite3 /tmp/orch_e2e.db < schema/001_initial.sql
--   sqlite3 /tmp/orch_e2e.db < schema/002_views.sql
--   sqlite3 /tmp/orch_e2e.db < schema/003_triggers.sql
--   sqlite3 /tmp/orch_e2e.db < schema/004_seed_transitions.sql
--   sqlite3 /tmp/orch_e2e.db < schema/005_recipe_guards.sql
--   sqlite3 /tmp/orch_e2e.db < tests/e2e-success.sql
--
-- Expected result:
--   - task-success ends in `completed`.
--   - attempt-1 ends in `succeeded` with `requested_model_class =
--     strong-reasoning` (escalation approved).
--   - attempt-reviewer ends in `succeeded` with `verdict = pass`.
--   - effect-1 ends in `observed`.
--   - task-history.sql returns a coherent chronology.

-- ============================================================================
-- Step 1: bootstrap root policy.
-- ============================================================================
.parameter init
.parameter set :policy_json '{"capabilities":["context.read","agent.delegate","effect.propose","effect.apply","result.submit","task.complete","decision.request","model.escalation.request","capability.escalation.request","skill.propose","skill.promote"],"model_ceiling":"strong-reasoning"}'
.parameter set :now '2026-07-21T15:00:00Z'
.read queries/bootstrap-root-policy.sql

-- ============================================================================
-- Step 2: start coordinator session.
-- ============================================================================
.parameter init
.parameter set :session_id 'session-success'
.parameter set :detail_json '{"purpose":"e2e-success"}'
.parameter set :now '2026-07-21T15:00:01Z'
.read queries/start-coordinator-session.sql

-- ============================================================================
-- Step 3: create the task. Initial model standard, ceiling strong-reasoning.
-- ============================================================================
.parameter init
.parameter set :task_id 'task-success'
.parameter set :objective 'demonstrate the success path end-to-end'
.parameter set :contract_json '{"schema_version":"1","objective":"demonstrate success path","acceptance_criteria":["task completes","reviewer passes"],"permitted_capabilities":["context.read","effect.propose","result.submit","decision.request","model.escalation.request"],"model_policy":{"initial_class":"standard","ceiling_class":"strong-reasoning","max_escalations":2},"retry_policy":{"max_attempts":4,"max_consecutive_no_progress":2,"max_same_failure_repetitions":2,"max_repair_attempts":2},"verification_policy":{"required":true,"minimum_independence":"separate-subagent"},"effect_policy":{"effects_allowed":true},"completion_authority":"coordinator"}'
.parameter set :contract_hash 'sha256:success-contract'
.parameter set :parent_task_id ''
.parameter set :now '2026-07-21T15:00:02Z'
.read queries/create-task.sql

-- ============================================================================
-- Step 4: select implementer specialist (recorded in the attempt row).
-- Activate the task and create attempt 1 with standard model.
-- ============================================================================
.parameter init
.parameter set :task_id 'task-success'
.parameter set :expected_ver 1
.parameter set :now '2026-07-21T15:00:03Z'
.read queries/activate-task.sql

.parameter init
.parameter set :attempt_id 'attempt-1'
.parameter set :task_id 'task-success'
.parameter set :expected_task_version 2
.parameter set :previous_attempt_id ''
.parameter set :session_id 'session-success'
.parameter set :execution_mode 'native-subagent'
.parameter set :specialist_spec_json '{"schema_version":"1","lifetime":"task-local","archetype":"implementer","skills":[],"requested_capabilities":["context.read","effect.propose","result.submit"],"model_policy":{"initial_class":"standard","ceiling_class":"strong-reasoning"},"delegation":{"allowed":false},"task_id":"task-success","task_version":2}'
.parameter set :specialist_spec_hash 'sha256:spec-1'
.parameter set :requested_caps_json '["context.read","effect.propose","result.submit"]'
.parameter set :requested_model_class 'standard'
.parameter set :selected_model_ref ''
.parameter set :observed_model_ref ''
.parameter set :model_verification 'requested-only'
.parameter set :idempotency_key 'idem-success-1'
.parameter set :now '2026-07-21T15:00:04Z'
.read queries/start-attempt.sql

-- ============================================================================
-- Step 5: simulate the subagent invoking and asking for stronger model.
-- The child returns a result with escalation_request.type=stronger-model
-- AND succeeds. The coordinator records the result with
-- outcome=needs-escalation first (proves the escalation flow), then
-- records a separate decision row.
--
-- In a real run, the host would invoke the subagent between start-attempt
-- and submit-attempt-result. Here we collapse the two writes for brevity.
-- ============================================================================

-- Open the escalation.
.parameter init
.parameter set :escalation_id 'escalation-1'
.parameter set :task_id 'task-success'
.parameter set :attempt_id 'attempt-1'
.parameter set :escalation_type 'stronger-model'
.parameter set :request_json '{"model_class":"strong-reasoning","reason":"cross-file reasoning required"}'
.parameter set :now '2026-07-21T15:00:05Z'
.read queries/open-escalation.sql

-- Coordinator decides: approved.
.parameter init
.parameter set :escalation_id 'escalation-1'
.parameter set :decision 'approved'
.parameter set :decision_json '{"reason":"evidence supports escalation","policy_check":"within ceiling"}'
.parameter set :new_model_class 'strong-reasoning'
.parameter set :attempt_id 'attempt-1'
.parameter set :now '2026-07-21T15:00:06Z'
.read queries/record-escalation-decision.sql

-- Submit the original attempt as succeeded (the child completed despite
-- also requesting a stronger model for next time).
.parameter init
.parameter set :attempt_id 'attempt-1'
.parameter set :outcome 'succeeded'
.parameter set :progress_class 'meaningful-progress'
.parameter set :failure_code ''
.parameter set :failure_fingerprint ''
.parameter set :observed_model_ref 'host-model-standard-v1'
.parameter set :model_verification 'host-reported'
.parameter set :result_json '{"schema_version":"1","task_id":"task-success","attempt_id":"attempt-1","outcome":"succeeded","summary":"prepared effect proposal","acceptance_evidence":[{"criterion":"task completes","status":"supported","evidence":"proposal registered"}],"artifacts":[],"effect_proposals":[{"schema_version":"1","effect_type":"file-change","target":"/tmp/demo.txt","description":"create demo file","payload":{"format":"replacement","content":"hello"},"risk":"low","requires_operator_approval":false,"preconditions":[{"kind":"sha256","target":"/tmp/demo.txt","expected":"sha256:missing"}],"expected_observations":["file exists with content hello"]}],"unresolved_findings":[],"decisions_requested":[],"progress":{"classification":"meaningful-progress"},"failure":null,"escalation_request":null,"confidence":0.85,"model_observation":{"requested_class":"standard","observed_reference":"host-model-standard-v1","model_verification":"host-reported"}}'
.parameter set :expected_task_version 3
.parameter set :advance_task_to ''
.parameter set :now '2026-07-21T15:00:07Z'
.read queries/submit-attempt-result.sql

-- ============================================================================
-- Step 6: register, prepare, apply, observe the effect.
-- ============================================================================
.parameter init
.parameter set :effect_id 'effect-1'
.parameter set :task_id 'task-success'
.parameter set :attempt_id 'attempt-1'
.parameter set :proposal_json '{"schema_version":"1","effect_type":"file-change","target":"/tmp/demo.txt","description":"create demo file","payload":{"format":"replacement","content":"hello"},"risk":"low","requires_operator_approval":false,"preconditions":[{"kind":"sha256","target":"/tmp/demo.txt","expected":"sha256:missing"}],"expected_observations":["file exists with content hello"]}'
.parameter set :proposal_hash 'sha256:proposal-1'
.parameter set :authority 'coordinator'
.parameter set :now '2026-07-21T15:00:08Z'
.read queries/register-effect.sql

.parameter init
.parameter set :effect_id 'effect-1'
.parameter set :approval_ref ''
.parameter set :now '2026-07-21T15:00:09Z'
.read queries/approve-effect.sql

.parameter init
.parameter set :effect_id 'effect-1'
.parameter set :now '2026-07-21T15:00:10Z'
.read queries/prepare-effect.sql

-- Coordinator would now use its own mutation tool to write /tmp/demo.txt.
-- In this SQL-only test we simulate by leaving the file at the host.

.parameter init
.parameter set :effect_id 'effect-1'
.parameter set :applied_at_iso '2026-07-21T15:00:11Z'
.parameter set :observation_ref ''
.parameter set :now '2026-07-21T15:00:11Z'
.read queries/record-effect-applied.sql

.parameter init
.parameter set :effect_id 'effect-1'
.parameter set :observation_json '{"after_sha256":"sha256:hello","verifier":"coordinator"}'
.parameter set :now '2026-07-21T15:00:12Z'
.read queries/record-effect-observation.sql

-- ============================================================================
-- Step 7: spawn the reviewer attempt.
-- ============================================================================
.parameter init
.parameter set :attempt_id 'attempt-reviewer'
.parameter set :task_id 'task-success'
.parameter set :expected_task_version 4
.parameter set :previous_attempt_id 'attempt-1'
.parameter set :session_id 'session-success'
.parameter set :execution_mode 'native-subagent'
.parameter set :specialist_spec_json '{"schema_version":"1","lifetime":"task-local","archetype":"reviewer","skills":[],"requested_capabilities":["context.read","result.submit","decision.request"],"model_policy":{"initial_class":"strong-reasoning","ceiling_class":"strong-reasoning"},"delegation":{"allowed":false},"task_id":"task-success","task_version":4}'
.parameter set :specialist_spec_hash 'sha256:spec-reviewer'
.parameter set :requested_caps_json '["context.read","result.submit","decision.request"]'
.parameter set :requested_model_class 'strong-reasoning'
.parameter set :selected_model_ref ''
.parameter set :observed_model_ref ''
.parameter set :model_verification 'requested-only'
.parameter set :idempotency_key 'idem-reviewer'
.parameter set :now '2026-07-21T15:00:13Z'
.read queries/start-attempt.sql

-- Submit reviewer result as succeeded (verdict = pass mapped to
-- outcome = succeeded).
.parameter init
.parameter set :attempt_id 'attempt-reviewer'
.parameter set :outcome 'succeeded'
.parameter set :progress_class 'meaningful-progress'
.parameter set :failure_code ''
.parameter set :failure_fingerprint ''
.parameter set :observed_model_ref 'host-model-strong-v1'
.parameter set :model_verification 'host-reported'
.parameter set :result_json '{"schema_version":"1","task_id":"task-success","reviewer_attempt_id":"attempt-reviewer","artifact_attempt_id":"attempt-1","verdict":"pass","findings":[{"criterion":"task completes","status":"supported","evidence":"file exists with expected hash"}],"confidence":0.93,"model_observation":{"requested_class":"strong-reasoning","observed_reference":"host-model-strong-v1","model_verification":"host-reported"}}'
.parameter set :expected_task_version 5
.parameter set :advance_task_to ''
.parameter set :now '2026-07-21T15:00:14Z'
.read queries/submit-attempt-result.sql

-- ============================================================================
-- Step 8: complete the task.
-- ============================================================================
.parameter init
.parameter set :task_id 'task-success'
.parameter set :expected_ver 6
.parameter set :evidence_json '{"verifier_attempt_id":"attempt-reviewer","verdict":"pass"}'
.parameter set :now '2026-07-21T15:00:15Z'
.read queries/complete-task.sql

-- ============================================================================
-- Step 9: close the session.
-- ============================================================================
.parameter init
.parameter set :session_id 'session-success'
.parameter set :now '2026-07-21T15:00:16Z'
.read queries/end-coordinator-session.sql

-- ============================================================================
-- Final assertions (manual): the database must show a coherent end-state.
-- ============================================================================
SELECT 'final_state' AS section,
       task_id, status, version, completed_at
FROM tasks WHERE task_id = 'task-success';

SELECT 'attempt_summary' AS section,
       attempt_id, attempt_number, status,
       requested_model_class, observed_model_reference, model_verification
FROM attempts
WHERE task_id = 'task-success'
ORDER BY attempt_number;

SELECT 'effect_summary' AS section,
       effect_id, status, authority,
       prepared_at, applied_at, observed_at
FROM effects
WHERE task_id = 'task-success';

SELECT 'session_summary' AS section,
       session_id, status, started_at, ended_at
FROM coordinator_sessions
WHERE session_id = 'session-success';

SELECT 'event_count' AS section, COUNT(*) AS n
FROM events
WHERE task_id = 'task-success';