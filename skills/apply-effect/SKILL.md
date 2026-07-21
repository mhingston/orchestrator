---
name: apply-effect
archetype: coordinator
purpose: The coordinator's only path for executing external effects. Walks prepare, apply, and observe.
binds: queries/register-effect.sql, queries/approve-effect.sql, queries/reject-effect.sql, queries/prepare-effect.sql, queries/record-effect-applied.sql, queries/record-effect-observation.sql, queries/record-effect-failed.sql, queries/record-effect-reconciliation.sql, queries/record-effect-needs-decision.sql, queries/observe-effect-after-reconciliation.sql
user-invocable: false
---

# apply-effect

Subagents propose. The coordinator decides and applies. This skill
is the only path the coordinator uses to mutate external state.

## When to use

The latest attempt has one or more `effect_proposals` and
`route-outcome` decided to proceed with application.

## Inputs

- The attempt row.
- The task contract (especially `effect_policy`).
- The root policy's `effect_policy`.

## Procedure

For each effect_proposal in order:

1. **Validate the proposal.**
   - Re-validate against `schemas/effect-proposal.schema.json`.
   - Confirm `target` is within the task's allowed scope.
   - Confirm `risk` matches the task's `effect_policy` and root
     `effect_policy`.

2. **Check preconditions.**
   - Read each precondition. For `kind = sha256`, compute the
     current hash of the target and compare. For `kind =
     file-exists` / `path-exists`, check the path. For `kind =
     command-exit`, run a non-mutating probe if possible.
   - If any precondition fails, mark the effect `rejected` via
     `queries/reject-effect.sql` with a structured reason and
     surface this to the operator.

3. **Check operator approval.**
   - `effect_policy.operator_approval_required_for` in the task
     contract may demand operator sign-off for certain risk
     classes.
   - If `requires_operator_approval = true` and the task contract
     requires operator approval for this class:
     - open a `decisions` row of `decision_type =
       approve-destructive-effect` or
       `approve-irreversible-effect`,
     - wait for the operator's resolution via
       `queries/resolve-decision.sql`,
     - if the operator rejects, mark the effect `rejected`.
   - If the task contract does not require operator approval but
     the root policy does, the same logic applies at the root
     level.

4. **Register the effect.**
   - Execute `queries/register-effect.sql` with the proposal JSON
     and `proposal_hash` (sha256 of the proposal).

5. **Approve the effect.**
   - Execute `queries/approve-effect.sql`. The transition
     `proposed -> approved` is enforced by the schema.

6. **Prepare the effect.**
   - Execute `queries/prepare-effect.sql`. This transitions
     `approved -> applying` and stamps `prepared_at`.
   - After this commit, the effect is volatile: a coordinator
     crash between prepare and `record-effect-applied` will leave
     the effect in `applying`. The next session reconciles.

7. **Apply the effect.**
   - Use the coordinator's mutation tool:
     - file edit (read current content, apply patch/replacement,
       write back),
     - shell command (capture exit code, stdout, stderr),
     - API call (POST/PUT/etc.),
     - message send,
     - ticket create/update.
   - Do not delegate this. The coordinator must use its own
     tools.
   - Capture the post-state (after-hash, exit code, response
     code).

8. **Record the outcome.**
   - On success: `queries/record-effect-applied.sql` then
     `queries/record-effect-observation.sql`. The observation
     must include the actual `after_sha256` (or equivalent).
   - On failure: `queries/record-effect-failed.sql` with a
     structured failure. Do not retry.
   - On uncertainty (could not determine whether the effect
     landed): `queries/record-effect-reconciliation.sql`. The
     effect is surfaced on the next startup.

9. **If reconciliation is required.**
   - On the next session, `reconcile-state` lists the effect.
   - The coordinator either:
     - reruns verification to determine state, then calls
       `observe-effect-after-reconciliation.sql` with a verified
       observation,
     - opens a `decisions` row of `decision_type = approve-effect`
       asking the operator what to do,
     - calls `record-effect-needs-decision.sql` to surface the
       uncertainty permanently.

10. **Never retry an uncertain effect automatically.**

## Output

- One or more `effects` rows in `applied`, `observed`, `failed`,
  `rejected`, or `reconciliation-required` status.
- Audit events for each transition.

## Exit conditions

- All effect_proposals for this attempt have reached a terminal
  status.
- An effect is in `reconciliation-required` and the operator
  must decide next session.

## What this skill must not do

- It must not apply an effect that was not first registered.
- It must not apply an effect whose policy demands operator
  approval without that approval.
- It must not auto-retry a `reconciliation-required` effect.
- It must not let a subagent perform any of these steps. The
  subagent's role ended at `proposal`.
- It must not pretend an effect applied when verification was
  uncertain.
- It must not modify files outside the proposed `target`.
- It must not run an effect whose `preconditions` did not hold
  at apply time.