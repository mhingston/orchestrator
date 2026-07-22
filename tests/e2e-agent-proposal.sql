-- tests/e2e-agent-proposal.sql
--
-- End-to-end test of the dynamic-agent flow.
-- Demonstrates:
--
--   1. Coordinator proposes a new bounded-subagent archetype
--      (queries/propose-agent.sql). An `agents` row is created with
--      status='proposed' and a `decisions` row of type
--      'approve-agent-promotion' opens.
--   2. Coordinator CANNOT promote the agent without the operator's
--      decision (promote-agent.sql aborts via the recipe_check
--      sentinel).
--   3. Operator resolves the decision as promote.
--   4. Coordinator runs promote-agent.sql; the agent transitions to
--      'promoted'.
--   5. The promoted agent is immutable.
--   6. A specialist spec pins the promoted agent by
--      name/version/content_hash; start-attempt.sql binds it and the
--      capability intersection still denies overreach (effect.apply).
--   7. Coordinator proposes a second agent; operator rejects it.
--   8. Coordinator proposes a third agent (task-local); operator
--      promotes it.
--
-- Run with:
--   rm -f /tmp/orch_agents.db
--   sqlite3 /tmp/orch_agents.db < schema/*.sql   # or apply in order
--   sqlite3 /tmp/orch_agents.db < tests/e2e-agent-proposal.sql

-- ============================================================================
-- Setup: root policy includes the agent.propose / agent.promote
-- capabilities. Start a coordinator session.
-- ============================================================================
.parameter init
.parameter set :policy_json '{"capabilities":["context.read","agent.delegate","effect.propose","effect.apply","result.submit","task.complete","decision.request","model.escalation.request","capability.escalation.request","skill.propose","skill.promote","agent.propose","agent.promote"],"model_ceiling":"strong-reasoning"}'
.parameter set :now '2026-07-22T09:00:00Z'
.read queries/bootstrap-root-policy.sql

.parameter init
.parameter set :session_id 'session-agents'
.parameter set :detail_json '{"purpose":"e2e-agent-proposal"}'
.parameter set :now '2026-07-22T09:00:01Z'
.read queries/start-coordinator-session.sql

-- ============================================================================
-- 1. Coordinator proposes agent #1 (shared scope, base archetype
--    implementer).
-- ============================================================================
.parameter init
.parameter set :agent_id 'agent-sql-1'
.parameter set :name 'sql-migration-specialist'
.parameter set :scope 'shared'
.parameter set :version '1'
.parameter set :content_hash 'sha256:sq-agent-v1-content'
.parameter set :content '# sql-migration-specialist v1: bounded-subagent, base implementer. Proposes migration patches as data; never applies.'
.parameter set :description 'Implementer-base specialist that drafts SQL migration patches as effect proposals.'
.parameter set :base_archetype 'implementer'
.parameter set :task_id ''
.parameter set :decision_id 'dec-agent-1'
.parameter set :now '2026-07-22T09:00:02Z'
.read queries/propose-agent.sql

SELECT 'after_propose_1' AS section, agent_id, name, scope, status, archetype_kind, base_archetype FROM agents;

-- ============================================================================
-- 2. Coordinator tries to promote WITHOUT operator decision.
--    Must abort (recipe_check sentinel rolls the transaction back).
-- ============================================================================
.parameter init
.parameter set :agent_id 'agent-sql-1'
.parameter set :decision_id 'dec-agent-1'
.parameter set :now '2026-07-22T09:00:03Z'
.read queries/promote-agent.sql

SELECT 'after_illegal_promote' AS section, agent_id, status FROM agents;

-- ============================================================================
-- 3. Operator resolves the decision as 'promote'.
-- ============================================================================
.parameter init
.parameter set :decision_id 'dec-agent-1'
.parameter set :resolution_json '{"decision":"promote","reason":"content is bounded, base archetype appropriate"}'
.parameter set :advance_task_to ''
.parameter set :expected_task_ver ''
.parameter set :now '2026-07-22T09:00:04Z'
.read queries/resolve-decision.sql

-- ============================================================================
-- 4. Coordinator runs promote-agent.sql. Agent transitions to 'promoted'.
-- ============================================================================
.parameter init
.parameter set :agent_id 'agent-sql-1'
.parameter set :decision_id 'dec-agent-1'
.parameter set :now '2026-07-22T09:00:05Z'
.read queries/promote-agent.sql

SELECT 'after_promote' AS section, agent_id, name, status, decided_at FROM agents;

-- ============================================================================
-- 5. Promoted agent is immutable. Any UPDATE fails.
-- ============================================================================
UPDATE agents SET content = 'tampered' WHERE agent_id = 'agent-sql-1';

SELECT 'after_tamper_attempt' AS section, agent_id, content FROM agents;

-- ============================================================================
-- 6. Bind the promoted agent into a specialist spec. The attempt's
--    capability intersection still denies overreach: the spec requests
--    effect.apply, which the task contract does not permit, so it
--    lands in denied_capabilities_json with denial_reason not_in_task.
-- ============================================================================
.parameter init
.parameter set :task_id 'task-agent-demo'
.parameter set :objective 'demonstrate a dynamic agent bound into a specialist spec'
.parameter set :contract_json '{"schema_version":"1","objective":"demonstrate dynamic agent binding","acceptance_criteria":["attempt binds the promoted agent"],"permitted_capabilities":["context.read","effect.propose","result.submit"],"model_policy":{"initial_class":"standard","ceiling_class":"strong-reasoning","max_escalations":1},"retry_policy":{"max_attempts":3,"max_consecutive_no_progress":2,"max_same_failure_repetitions":2,"max_repair_attempts":1},"verification_policy":{"required":false},"effect_policy":{"effects_allowed":true},"completion_authority":"coordinator"}'
.parameter set :contract_hash 'sha256:agent-demo-contract'
.parameter set :parent_task_id ''
.parameter set :now '2026-07-22T09:00:06Z'
.read queries/create-task.sql

.parameter init
.parameter set :attempt_id 'attempt-dyn-1'
.parameter set :task_id 'task-agent-demo'
.parameter set :expected_task_version 1
.parameter set :previous_attempt_id ''
.parameter set :session_id 'session-agents'
.parameter set :execution_mode 'native-subagent'
.parameter set :specialist_spec_json '{"schema_version":"1","lifetime":"task-local","archetype":"implementer","agent":{"name":"sql-migration-specialist","version":"1","content_hash":"sha256:sq-agent-v1-content"},"skills":[],"requested_capabilities":["context.read","effect.propose","effect.apply","result.submit"],"model_policy":{"initial_class":"standard","ceiling_class":"strong-reasoning"},"delegation":{"allowed":false},"task_id":"task-agent-demo","task_version":1}'
.parameter set :specialist_spec_hash 'sha256:spec-dyn-1'
.parameter set :requested_caps_json '["context.read","effect.propose","effect.apply","result.submit"]'
.parameter set :requested_model_class 'standard'
.parameter set :selected_model_ref ''
.parameter set :observed_model_ref ''
.parameter set :model_verification 'requested-only'
.parameter set :idempotency_key 'idem-dyn-1'
.parameter set :now '2026-07-22T09:00:07Z'
.read queries/start-attempt.sql

SELECT 'dynamic_agent_attempt' AS section,
       attempt_id, status,
       json_extract(specialist_spec_json, '$.agent.name') AS pinned_agent,
       json_extract(specialist_spec_json, '$.agent.content_hash') AS pinned_hash
FROM attempts WHERE attempt_id = 'attempt-dyn-1';

SELECT 'capability_delta' AS section,
       granted_capabilities_json, denied_capabilities_json, denial_reason
FROM attempts WHERE attempt_id = 'attempt-dyn-1';

-- ============================================================================
-- 7. Coordinator proposes agent #2; operator rejects it.
-- ============================================================================
.parameter init
.parameter set :agent_id 'agent-free-1'
.parameter set :name 'free-form-writer'
.parameter set :scope 'shared'
.parameter set :version '1'
.parameter set :content_hash 'sha256:ff-agent-v1-content'
.parameter set :content '# free-form-writer v1: base planner. Drafts prose plans.'
.parameter set :description 'Planner-base agent that drafts free-form prose.'
.parameter set :base_archetype 'planner'
.parameter set :task_id ''
.parameter set :decision_id 'dec-agent-2'
.parameter set :now '2026-07-22T09:00:08Z'
.read queries/propose-agent.sql

.parameter init
.parameter set :decision_id 'dec-agent-2'
.parameter set :resolution_json '{"decision":"reject","reason":"output contract is not structured JSON"}'
.parameter set :advance_task_to ''
.parameter set :expected_task_ver ''
.parameter set :now '2026-07-22T09:00:09Z'
.read queries/resolve-decision.sql

.parameter init
.parameter set :agent_id 'agent-free-1'
.parameter set :decision_id 'dec-agent-2'
.parameter set :now '2026-07-22T09:00:10Z'
.read queries/reject-agent.sql

SELECT 'after_reject' AS section, agent_id, name, status, decided_at FROM agents WHERE agent_id = 'agent-free-1';

-- ============================================================================
-- 8. Coordinator proposes agent #3 (task-local); operator promotes it.
-- ============================================================================
.parameter init
.parameter set :agent_id 'agent-tl-1'
.parameter set :name 'demo-task-helper'
.parameter set :scope 'task-local'
.parameter set :version '1'
.parameter set :content_hash 'sha256:tl-agent-v1-content'
.parameter set :content '# demo-task-helper v1: base investigator. Gathers evidence for task-agent-demo only.'
.parameter set :description 'Investigator-base task-local agent for the demo task.'
.parameter set :base_archetype 'investigator'
.parameter set :task_id 'task-agent-demo'
.parameter set :decision_id 'dec-agent-3'
.parameter set :now '2026-07-22T09:00:11Z'
.read queries/propose-agent.sql

.parameter init
.parameter set :decision_id 'dec-agent-3'
.parameter set :resolution_json '{"decision":"promote","reason":"approved"}'
.parameter set :advance_task_to ''
.parameter set :expected_task_ver ''
.parameter set :now '2026-07-22T09:00:12Z'
.read queries/resolve-decision.sql

.parameter init
.parameter set :agent_id 'agent-tl-1'
.parameter set :decision_id 'dec-agent-3'
.parameter set :now '2026-07-22T09:00:13Z'
.read queries/promote-agent.sql

SELECT 'final' AS section, agent_id, name, scope, status, base_archetype FROM agents;

-- ============================================================================
-- Final assertions
-- ============================================================================
SELECT 'agents_count' AS section, COUNT(*) AS n FROM agents;
SELECT 'proposed_count' AS section, COUNT(*) AS n FROM agents WHERE status = 'proposed';
SELECT 'promoted_count' AS section, COUNT(*) AS n FROM agents WHERE status = 'promoted';
SELECT 'rejected_count' AS section, COUNT(*) AS n FROM agents WHERE status = 'rejected';

SELECT 'bounded_only' AS section, COUNT(*) AS non_bounded
FROM agents WHERE archetype_kind <> 'bounded-subagent';

SELECT 'decisions_for_agents' AS section, decision_id, decision_type, status
FROM decisions WHERE decision_type = 'approve-agent-promotion';

SELECT 'agent_events' AS section, kind FROM events WHERE kind LIKE 'agent.%' ORDER BY event_id;
