---
name: orchestrate-work
archetype: coordinator
purpose: Top-level coordinator loop. Owns the task outcome and routes work through the other coordinator skills.
binds: queries/start-coordinator-session.sql, queries/end-coordinator-session.sql, queries/task-summary.sql
depends: contract-task, decompose-task, select-specialist, delegate-agent, evaluate-result, route-outcome, apply-effect, verify-result, reconcile-state
user-invocable: false
---

# orchestrate-work

The coordinator's entry point. Reads durable state, runs the canonical
workflow, and delegates everything that is not its direct
responsibility to narrower skills.

## When to use

You are the coordinator and the operator has given you a request, or the
prior coordinator session was interrupted and you are resuming.

## Inputs

- An open database (path known to the host's SQLite capability).
- An operator request (string or already-structured), or a task_id
  to resume.
- A coordinator session id (the host may generate one via
  `'session-' || lower(hex(randomblob(16)))`).

## Procedure

1. **Bootstrap (once per database lifetime).**
   - Read `queries/bootstrap-root-policy.sql` and execute it.
   - This is idempotent. Re-running is harmless.

2. **Start or resume the session.**
   - Execute `queries/start-coordinator-session.sql` with a fresh
     session id.
   - Read its result. The recipe returns lists of:
     - interrupted tasks,
     - open decisions,
     - effects to reconcile.
   - Surface each to the operator before proceeding.

3. **Reconcile stale state.**
   - Invoke `skills/reconcile-state/SKILL.md` and walk the lists.

4. **Contract the operator request.**
   - If the operator provided a task_id, read its contract and proceed
     to step 5.
   - Otherwise invoke `skills/contract-task/SKILL.md` to produce a
     task contract from the operator's request.
   - Execute `queries/create-task.sql` to persist the task.

5. **Decide whether decomposition is required.**
   - Invoke `skills/decompose-task/SKILL.md`.
   - If it returns child tasks, loop back to step 4 for each leaf
     task before proceeding. The parent stays in `ready` until its
     children complete (the recipe allows `ready -> active` once the
     parent is bound to its own attempt).

6. **Select a specialist for the leaf task.**
   - Invoke `skills/select-specialist/SKILL.md`.

7. **Create an attempt.**
   - Execute `queries/start-attempt.sql`. The recipe computes the
     granted capability intersection, writes the attempt row, and
     transitions the task to `active` if it was `ready`.
   - Read `attempt_capability_delta` to see what was granted/denied.
   - If `denied` is non-empty, surface this to the operator before
     invoking the subagent.

8. **Invoke the host-native subagent.**
   - Invoke `skills/delegate-agent/SKILL.md`.

9. **Validate and persist the result.**
   - Invoke `skills/evaluate-result/SKILL.md`.
   - On success, execute `queries/submit-attempt-result.sql` with
     `outcome = 'succeeded'` and the verified result.
   - On other outcomes, execute the same recipe with the matching
     outcome string and a structured `failure` block when relevant.

10. **Route based on outcome.**
    - Invoke `skills/route-outcome/SKILL.md`.

11. **Apply effects.**
    - For each effect proposal in the result, execute:
      - `queries/register-effect.sql`
      - `queries/approve-effect.sql` (after policy check)
      - `queries/prepare-effect.sql`
      - apply the effect using coordinator tools (file edit, shell,
        API call, message send, ticket create)
      - `queries/record-effect-applied.sql`
      - `queries/record-effect-observation.sql`
    - Follow the procedure in `skills/apply-effect/SKILL.md` for the
      full lifecycle.

12. **Verify.**
    - Invoke `skills/verify-result/SKILL.md` to spawn an independent
      reviewer attempt.
    - Submit the reviewer result with `queries/submit-attempt-result.sql`.

13. **Create repair work when review fails.**
    - Route the repair through a new implementer attempt; do not let
      the reviewer perform the repair.

14. **Complete.**
    - When verification passes and acceptance criteria are supported,
      execute `queries/complete-task.sql`.
    - The recipe bumps the task version, transitions to `completed`,
      and clears `active_attempt_id`.

15. **Loop or close.**
    - If the task is not yet `completed`, return to step 6 for the
      next attempt.
    - When the task is terminal, execute
      `queries/end-coordinator-session.sql` if there is no other work
      to do in this session.

## Exit conditions

- The task has a terminal status (`completed`, `failed`, `cancelled`).
- The session has no further work.
- An operator decision is required — surface the open decision and
  stop.

## Composition

This skill composes:

- `skills/contract-task/SKILL.md`
- `skills/decompose-task/SKILL.md`
- `skills/select-specialist/SKILL.md`
- `skills/delegate-agent/SKILL.md`
- `skills/evaluate-result/SKILL.md`
- `skills/route-outcome/SKILL.md`
- `skills/apply-effect/SKILL.md`
- `skills/verify-result/SKILL.md`
- `skills/reconcile-state/SKILL.md`

It does not contain the policy those skills express; it only chooses
when to invoke them.

## What this skill must not do

- It must not invent SQL. Every durable write goes through a recipe
  in `queries/`.
- It must not invoke a subagent without a persisted attempt row.
- It must not skip evaluation. Every result is validated before being
  persisted.
- It must not retry an uncertain effect automatically.
- It must not overwrite a terminal attempt.
- It must not promote a task-local skill to a shared skill.
- It must not commit a child contract that violates parent narrowing.

## Failure handling

- If any recipe in `queries/` fails with a CHECK constraint on
  `recipe_check`, the coordinator must roll back, re-read the task's
  current state, and re-decide. The recipe intentionally aborts on
  zero-row updates so a stale `expected_version` cannot silently
  succeed.
- If a recipe fails with a transition trigger error, the coordinator
  must walk the task history, repair the operator-visible state, and
  re-decide. Transition errors are diagnostic, not transient.
- If a subagent returns invalid JSON, treat it as
  `failure_code = invalid-result` and route through `route-outcome`
  (likely a retry with a stronger model or a different specialist).