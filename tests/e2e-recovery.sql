-- tests/e2e-recovery.sql
--
-- Recovery flow. Verifies:
--
--   1. Coordinator can be restarted mid-attempt and the database alone
--      is sufficient to reconstruct orchestration state.
--   2. An effect left in `applying` when the coordinator restarts is
--      moved to `reconciliation-required`.
--   3. The history is recoverable after closing and reopening the DB.
--
-- Run with:
--   rm -f /tmp/orch_recover.db
--   sqlite3 /tmp/orch_recover.db < schema/001_initial.sql
--   sqlite3 /tmp/orch_recover.db < schema/002_views.sql
--   sqlite3 /tmp/orch_recover.db < schema/003_triggers.sql
--   sqlite3 /tmp/orch_recover.db < schema/004_seed_transitions.sql
--   sqlite3 /tmp/orch_recover.db < schema/005_recipe_guards.sql
--   sqlite3 /tmp/orch_recover.db < tests/e2e-recovery.sql

-- ============================================================================
-- Phase 1: build a task with one approved+applying effect.
-- ============================================================================
.parameter init
.parameter set :policy_json '{"capabilities":["context.read","effect.propose","effect.apply","result.submit"],"model_ceiling":"strong-reasoning"}'
.parameter set :now '2026-07-21T17:00:00Z'
.read queries/bootstrap-root-policy.sql

.parameter init
.parameter set :session_id 'session-1'
.parameter set :detail_json '{"purpose":"recovery-phase1"}'
.parameter set :now '2026-07-21T17:00:01Z'
.read queries/start-coordinator-session.sql

.parameter init
.parameter set :task_id 'task-rec'
.parameter set :objective 'recovery test'
.parameter set :contract_json '{"schema_version":"1","permitted_capabilities":["context.read","effect.propose","result.submit"],"verification_policy":{"required":false},"effect_policy":{"effects_allowed":true},"completion_authority":"coordinator"}'
.parameter set :contract_hash 'sha256:rec'
.parameter set :parent_task_id ''
.parameter set :now '2026-07-21T17:00:02Z'
.read queries/create-task.sql

.parameter init
.parameter set :task_id 'task-rec'
.parameter set :expected_ver 1
.parameter set :now '2026-07-21T17:00:03Z'
.read queries/activate-task.sql

.parameter init
.parameter set :attempt_id 'att-rec'
.parameter set :task_id 'task-rec'
.parameter set :expected_task_version 2
.parameter set :previous_attempt_id ''
.parameter set :session_id 'session-1'
.parameter set :execution_mode 'native-subagent'
.parameter set :specialist_spec_json '{"archetype":"implementer"}'
.parameter set :specialist_spec_hash 'sha256:s'
.parameter set :requested_caps_json '["context.read","effect.propose","result.submit"]'
.parameter set :requested_model_class 'standard'
.parameter set :selected_model_ref ''
.parameter set :observed_model_ref ''
.parameter set :model_verification 'requested-only'
.parameter set :idempotency_key 'idem-rec'
.parameter set :now '2026-07-21T17:00:04Z'
.read queries/start-attempt.sql

-- Register, approve, and prepare an effect (leaves it in `applying`).
.parameter init
.parameter set :effect_id 'eff-rec'
.parameter set :task_id 'task-rec'
.parameter set :attempt_id 'att-rec'
.parameter set :proposal_json '{"effect_type":"file-change","target":"/tmp/recovery.txt"}'
.parameter set :proposal_hash 'sha256:p'
.parameter set :authority 'coordinator'
.parameter set :now '2026-07-21T17:00:05Z'
.read queries/register-effect.sql

.parameter init
.parameter set :effect_id 'eff-rec'
.parameter set :approval_ref ''
.parameter set :now '2026-07-21T17:00:06Z'
.read queries/approve-effect.sql

.parameter init
.parameter set :effect_id 'eff-rec'
.parameter set :now '2026-07-21T17:00:07Z'
.read queries/prepare-effect.sql

SELECT 'phase1_state' AS section,
       effect_id, status, authority, prepared_at
FROM effects WHERE effect_id = 'eff-rec';

-- ============================================================================
-- Phase 2: simulate a crash by starting a NEW session while session-1 is
-- still active. start-coordinator-session.sql marks the prior session
-- interrupted and moves any `applying` effect to
-- `reconciliation-required`.
-- ============================================================================
.parameter init
.parameter set :session_id 'session-2'
.parameter set :detail_json '{"purpose":"recovery-phase2"}'
.parameter set :now '2026-07-21T17:00:08Z'
.read queries/start-coordinator-session.sql

SELECT 'phase2_effect' AS section,
       effect_id, status, failure_detail
FROM effects WHERE effect_id = 'eff-rec';

SELECT 'phase2_sessions' AS section,
       session_id, status
FROM coordinator_sessions ORDER BY started_at;

-- ============================================================================
-- Phase 3: operator decides what to do with the uncertain effect.
-- Resolution: it actually landed (we simulate), so we move to observed.
-- ============================================================================
.parameter init
.parameter set :effect_id 'eff-rec'
.parameter set :observation_json '{"after_sha256":"sha256:observed","verifier":"operator"}'
.parameter set :now '2026-07-21T17:00:09Z'
.read queries/observe-effect-after-reconciliation.sql

SELECT 'phase3_effect' AS section,
       effect_id, status, observed_at, observation_json
FROM effects WHERE effect_id = 'eff-rec';

-- ============================================================================
-- Phase 4: history reconstruction (proves the DB alone is sufficient).
-- ============================================================================
.parameter init
.parameter set :task_id 'task-rec'
.read queries/task-history.sql