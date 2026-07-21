---
name: reconcile-state
archetype: coordinator
purpose: Run at every coordinator startup to recover from interrupted state and surface things needing attention.
binds: queries/reconcile-on-startup.sql, queries/task-summary.sql, queries/task-history.sql
user-invocable: false
---

# reconcile-state

The first skill the coordinator runs after `start-coordinator-session`.
Closes stale state, surfaces interrupted work, and refuses to
auto-retry uncertain effects.

## When to use

Immediately after `start-coordinator-session.sql`. Always.

## Inputs

- The output of `start-coordinator-session.sql`:
  - interrupted tasks,
  - open decisions,
  - effects to reconcile.

## Procedure

1. **Mark interrupted sessions closed.**
   - `start-coordinator-session.sql` already does this inline.

2. **Mark running attempts interrupted.**
   - Same. The new session cannot assume the prior attempt made
     progress.

3. **Move `applying` effects to `reconciliation-required`.**
   - Same. The effect may or may not have landed; the
     coordinator will not assume it did.

4. **Walk the interrupted tasks list.**
   - For each interrupted task, read `task-history.sql`.
   - Decide whether to:
     - resume (if the operator has indicated this is OK),
     - fail (if the task has clearly run out of options),
     - leave blocked (if the operator needs to weigh in).
   - Open `decisions` rows for anything that is genuinely
     operator-facing.

5. **Walk the open decisions list.**
   - Surface each to the operator.
   - Do not auto-resolve any decision. Operator answers go
     through `queries/resolve-decision.sql`.

6. **Walk the effects to reconcile list.**
   - For each, decide:
     - if the post-state can be observed deterministically (read
       the file, query the API), do so and call
       `observe-effect-after-reconciliation.sql` with the
       verified observation,
     - if it cannot, open a `decisions` row of
       `decision_type = approve-effect` asking the operator
       what to do,
     - if the operator has indicated it is unsafe, call
       `record-effect-failed.sql`.
   - **Do not auto-retry.**

7. **Refuse automatic retries of uncertain effects.**
   - The previous run may have intended to retry a failed
     effect. This skill ignores that intent. Retries of
     uncertain effects require operator authority.

8. **Surface blocked tasks.**
   - Read `tasks_needing_attention`. For each:
     - read its history,
     - read its open decisions and escalations,
     - present a one-paragraph summary to the operator.

## Output

- All `running` attempts transitioned to `interrupted`.
- All `applying` effects transitioned to `reconciliation-required`.
- Zero or more `decisions` rows opened.
- A structured summary to the operator listing what needs
  attention.

## Exit conditions

- All stale state has been reconciled.
- The operator has been informed of every interrupted task,
  every open decision, every effect requiring reconciliation.

## What this skill must not do

- It must not auto-retry an `uncertain` effect.
- It must not auto-resolve an `open` decision.
- It must not assume a prior subagent completed work.
- It must not promote a task-local skill.
- It must not skip the operator briefing. The operator is the
  only entity that can approve destructive effects and shared-skill
  promotion.