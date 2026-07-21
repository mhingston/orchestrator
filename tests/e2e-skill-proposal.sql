-- tests/e2e-skill-proposal.sql
--
-- End-to-end test of the dynamic-skill flow.
-- Demonstrates:
--
--   1. Coordinator proposes a new skill (queries/propose-skill.sql).
--      A `skills` row is created with status='proposed' and a
--      `decisions` row of type 'approve-skill-promotion' opens.
--   2. Coordinator CANNOT promote the skill without the operator's
--      decision (promote-skill.sql aborts).
--   3. Operator resolves the decision as promote.
--   4. Coordinator runs promote-skill.sql; the skill transitions to
--      'promoted'.
--   5. The promoted skill is immutable.
--   6. Coordinator proposes a second skill; operator rejects it.
--   7. Coordinator proposes a third skill; operator promotes it.
--
-- Run with:
--   rm -f /tmp/orch_skills.db
--   sqlite3 /tmp/orch_skills.db < schema/*.sql
--   sqlite3 /tmp/orch_skills.db < tests/e2e-skill-proposal.sql

-- ============================================================================
-- Setup
-- ============================================================================
.parameter init
.parameter set :policy_json '{"capabilities":["context.read","agent.delegate","effect.propose","effect.apply","result.submit","task.complete","decision.request","model.escalation.request","capability.escalation.request","skill.propose","skill.promote"],"model_ceiling":"strong-reasoning"}'
.parameter set :now '2026-07-21T21:00:00Z'
.read queries/bootstrap-root-policy.sql

.parameter init
.parameter set :session_id 'session-skills'
.parameter set :detail_json '{"purpose":"e2e-skill-proposal"}'
.parameter set :now '2026-07-21T21:00:01Z'
.read queries/start-coordinator-session.sql

-- ============================================================================
-- 1. Coordinator proposes skill #1 (shared scope).
-- ============================================================================
.parameter init
.parameter set :skill_id 'skill-pm-1'
.parameter set :name 'postgres-migrations'
.parameter set :scope 'shared'
.parameter set :version '1'
.parameter set :content_hash 'sha256:pm-v1-content'
.parameter set :content '# postgres-migrations v1: snapshot, apply in transaction, verify.'
.parameter set :description 'Apply Postgres migrations safely with rollback support.'
.parameter set :task_id ''
.parameter set :decision_id 'dec-pm-1'
.parameter set :now '2026-07-21T21:00:02Z'
.read queries/propose-skill.sql

SELECT 'after_propose_1' AS section, skill_id, name, scope, status FROM skills;

-- ============================================================================
-- 2. Coordinator tries to promote WITHOUT operator decision.
--    Must abort (CHECK constraint on recipe_check).
-- ============================================================================
.parameter init
.parameter set :skill_id 'skill-pm-1'
.parameter set :decision_id 'dec-pm-1'
.parameter set :now '2026-07-21T21:00:03Z'
.read queries/promote-skill.sql

SELECT 'after_illegal_promote' AS section, skill_id, status FROM skills;

-- ============================================================================
-- 3. Operator resolves the decision as 'promote'.
-- ============================================================================
.parameter init
.parameter set :decision_id 'dec-pm-1'
.parameter set :resolution_json '{"decision":"promote","reason":"content looks good and is bounded"}'
.parameter set :advance_task_to ''
.parameter set :expected_task_ver ''
.parameter set :now '2026-07-21T21:00:04Z'
.read queries/resolve-decision.sql

-- ============================================================================
-- 4. Coordinator runs promote-skill.sql. Skill transitions to 'promoted'.
-- ============================================================================
.parameter init
.parameter set :skill_id 'skill-pm-1'
.parameter set :decision_id 'dec-pm-1'
.parameter set :now '2026-07-21T21:00:05Z'
.read queries/promote-skill.sql

SELECT 'after_promote' AS section, skill_id, name, status, decided_at FROM skills;

-- ============================================================================
-- 5. Promoted skill is immutable. Any UPDATE fails.
-- ============================================================================
UPDATE skills SET content = 'tampered' WHERE skill_id = 'skill-pm-1';

SELECT 'after_tamper_attempt' AS section, skill_id, content FROM skills;

-- ============================================================================
-- 6. Coordinator proposes skill #2; operator rejects it.
-- ============================================================================
.parameter init
.parameter set :skill_id 'skill-rb-1'
.parameter set :name 'rollback-planning'
.parameter set :scope 'shared'
.parameter set :version '1'
.parameter set :content_hash 'sha256:rb-v1-content'
.parameter set :content '# rollback-planning v1'
.parameter set :description 'Plan and verify database rollbacks.'
.parameter set :task_id ''
.parameter set :decision_id 'dec-rb-1'
.parameter set :now '2026-07-21T21:00:06Z'
.read queries/propose-skill.sql

.parameter init
.parameter set :decision_id 'dec-rb-1'
.parameter set :resolution_json '{"decision":"reject","reason":"lacks example rollback plan"}'
.parameter set :advance_task_to ''
.parameter set :expected_task_ver ''
.parameter set :now '2026-07-21T21:00:07Z'
.read queries/resolve-decision.sql

.parameter init
.parameter set :skill_id 'skill-rb-1'
.parameter set :decision_id 'dec-rb-1'
.parameter set :now '2026-07-21T21:00:08Z'
.read queries/reject-skill.sql

SELECT 'after_reject' AS section, skill_id, name, status, decided_at FROM skills WHERE skill_id = 'skill-rb-1';

-- ============================================================================
-- 7. Coordinator proposes skill #3 (task-local); operator promotes it.
-- ============================================================================
.parameter init
.parameter set :skill_id 'skill-tl-1'
.parameter set :name 'per-task-context'
.parameter set :scope 'task-local'
.parameter set :version '1'
.parameter set :content_hash 'sha256:tl-v1-content'
.parameter set :content '# per-task-context v1'
.parameter set :description 'Per-task context gathering skill.'
.parameter set :task_id 'task-not-yet-created'
.parameter set :decision_id 'dec-tl-1'
.parameter set :now '2026-07-21T21:00:09Z'
.read queries/propose-skill.sql

.parameter init
.parameter set :decision_id 'dec-tl-1'
.parameter set :resolution_json '{"decision":"promote","reason":"approved"}'
.parameter set :advance_task_to ''
.parameter set :expected_task_ver ''
.parameter set :now '2026-07-21T21:00:10Z'
.read queries/resolve-decision.sql

.parameter init
.parameter set :skill_id 'skill-tl-1'
.parameter set :decision_id 'dec-tl-1'
.parameter set :now '2026-07-21T21:00:11Z'
.read queries/promote-skill.sql

SELECT 'final' AS section, skill_id, name, scope, status FROM skills;

-- ============================================================================
-- Final assertions
-- ============================================================================
SELECT 'skills_count' AS section, COUNT(*) AS n FROM skills;
SELECT 'proposed_count' AS section, COUNT(*) AS n FROM skills WHERE status = 'proposed';
SELECT 'promoted_count' AS section, COUNT(*) AS n FROM skills WHERE status = 'promoted';
SELECT 'rejected_count' AS section, COUNT(*) AS n FROM skills WHERE status = 'rejected';

SELECT 'decisions_for_skills' AS section, decision_id, decision_type, status FROM decisions WHERE decision_type = 'approve-skill-promotion';

SELECT 'skill_events' AS section, kind FROM events WHERE kind LIKE 'skill.%' ORDER BY event_id;