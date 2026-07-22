# Operating guide

This guide is the coordinator's *manual*. It walks through the canonical
workflow and the two required first demonstrations.

## Coordinator startup

```text
1. Run queries/bootstrap-root-policy.sql against an empty database.
   This seeds the singleton root_policy row.
2. Run queries/start-coordinator-session.sql.
   This opens the active session and reconciles any stale state from a
   prior run as a side effect.
3. Read docs/limitations.md and confirm the host supports the features
   the current task may need (e.g. model selection, file edit).
```

After startup, the coordinator's job is to contract work and delegate
it. The coordinator does not invent SQL; it reads the recipes in
`queries/` and uses them.

## Coordinator workflow

```text
1. Start coordinator session.                      [recipe: start-coordinator-session]
2. Reconcile stale state.                          [skill: reconcile-state]
3. Contract the operator request.                  [skill: contract-task]
4. Persist the task.                               [recipe: create-task]
5. Decide whether decomposition is required.       [skill: decompose-task]
   If yes, repeat 4–5 for each child before proceeding.
6. Select a specialist for the leaf task.          [skill: select-specialist]
7. Create an attempt.                              [recipe: start-attempt]
8. Inspect the capability delta.                   [skill: evaluate-result, pre-invocation]
9. Invoke the host-native subagent.                [skill: delegate-agent]
10. Validate and persist the result.               [recipe: submit-attempt-result]
11. Route based on outcome.                        [skill: route-outcome]
12. Apply effects only through the coordinator.    [skill: apply-effect]
13. Verify independently.                          [skill: verify-result]
14. Create repair work when review fails.          [skill: route-outcome]
15. Complete only when acceptance criteria are supported.
                                                   [recipe: complete-task]
16. End coordinator session.                       [recipe: end-coordinator-session]
```

## First demonstration — success path

The success path is a vertical slice from operator request to verified
completion. It is the minimum proof that the system works.

```text
1. Start coordinator session.
2. Create task:
     initial model = standard
     ceiling       = strong-reasoning
     retry policy  = max_attempts: 4
3. Select implementer specialist.
4. Record attempt 1.
5. Invoke subagent (standard model).
6. Receive stronger-model escalation request.
7. Record and approve escalation (queries/record-escalation-decision.sql).
8. Record attempt 2.
9. Invoke stronger-model subagent where supported.
10. Receive succeeded result with one effect proposal.
11. Record effect (queries/register-effect.sql).
12. Prepare effect (queries/prepare-effect.sql).
13. Coordinator applies effect.
14. Record applied (queries/record-effect-outcome.sql).
15. Record observation.
16. Create reviewer attempt.
17. Reviewer passes.
18. Complete task (queries/complete-task.sql).
19. Close and reopen SQLite (queries/task-history.sql).
20. Reconstruct full history.
```

## First demonstration — failure path

```text
1. Child requests frontier model.
2. Task ceiling is strong-reasoning.
3. Coordinator records rejected escalation.
4. Coordinator creates another attempt; it also fails.
5. Attempt limit reached.
6. Task moves to needs-decision.
7. No further child is invoked.
8. Operator decision recorded (queries/resolve-decision.sql).
9. Task resumes or fails per operator choice.
10. State survives restart.
```

## Retry and escalation routing

### Successful result

```text
1. Validate evidence (skill: evaluate-result).
2. Register effect proposals (recipe: register-effect).
3. Apply approved effects (skill: apply-effect).
4. Run deterministic checks.
5. Run a reviewer (skill: verify-result).
6. Complete only after verification.
```

### Stronger-model request

The coordinator approves only when *all* of these hold:

- allowed by task policy,
- below the task ceiling,
- below the root ceiling,
- escalation count < max_escalations,
- the request is justified by evidence,
- the next attempt changes strategy.

The recipe `record-escalation-decision.sql` persists:

- request,
- decision,
- requested model,
- host selection capability,
- observed model metadata.

### Failed attempt

Retry only when:

- failure is retriable,
- total attempts remain,
- no-progress budget remains,
- repeated-failure budget remains,
- the coordinator can name a *strategy change*.

Valid strategy changes:

- stronger model,
- different specialist archetype,
- different skills,
- additional context,
- narrower contract,
- dependency resolution,
- operator clarification.

### Blocked attempt

A blocked result must state:

- the blocker,
- evidence gathered,
- what would unblock it.

The coordinator either:

- resolves the blocker,
- creates a dependency task,
- asks the operator,
- leaves the task durably blocked.

### Limit exceeded

When any limit is reached:

- do *not* invoke another subagent automatically,
- transition to `blocked` or `needs-decision`,
- record the exceeded limit,
- present attempt history and options to the operator.

### Review failure

Reviewer findings create a repair attempt. The reviewer does not perform
the repair.

## External effects (no Git, no workspace)

```text
1. Subagent returns a patch / replacement / command proposal.
2. Coordinator registers the effect.
3. Coordinator writes a SHA-256 precondition on the target.
4. Coordinator marks the effect approved and then applying.
5. Coordinator edits the file (or runs the command) in place.
6. Coordinator records the after-state hash.
7. Coordinator runs verification.
8. Coordinator records the observation.
9. Reviewer inspects current state.
```

A failed review produces another repair proposal against current state.
There is no merge conflict to manage.

## Restart and recovery

On coordinator startup:

1. The new session is opened inside a `BEGIN IMMEDIATE` transaction.
2. The recipe detects any existing active session and marks it
   `interrupted`.
3. All running attempts for that session are marked `interrupted`.
4. All effects for that session in `applying` are moved to
   `reconciliation-required`.
5. The recipe returns lists of blocked tasks, open decisions, and
   uncertain effects.
6. No automatic retries are issued. The coordinator walks the lists
   and decides.

This is the only recovery mechanism. There is no watchdog and no
orphan-cleaner daemon.

## How to add a new capability

Capabilities are policy, not code. To add a new capability:

1. Add it to the vocabulary in `schemas/task-contract.schema.json`.
2. Add the grant rule to `root_policy.policy_json`.
3. Update the per-archetype default in `AGENTS.md` if relevant.
4. Update `docs/architecture.md` so the vocabulary stays in sync.

No code changes are required; the recipes already persist whatever set
the recipe computed.

## How to add a new transition

1. Add the row to the appropriate `allowed_*_transitions` table.
2. Add the row to the `INSERT` seed in
   `schema/004_seed_transitions.sql`.
3. Update `docs/state-model.md`.
4. Update the corresponding `evaluate-result` rule and add a new
   scenario to `evals/scenarios.yaml`.

No trigger rewrites are needed — triggers reference the transition
tables by name.

## How to add a new skill

1. Create `skills/<skill-name>/SKILL.md`.
2. The skill must be self-contained: it must not assume a host
   primitive beyond the ones documented in `docs/limitations.md`.
3. If the skill is a coordinator skill, register it in
   `skills/orchestrate-work/SKILL.md`.
4. If the skill is an archetype skill, register it in the relevant
   `skills/<archetype>/SKILL.md` composition section.
5. If the skill might be promoted to a shared skill, it must include a
   `content_hash` field the host can compute (see
   `schemas/specialist-spec.schema.json`).

A task-local skill is *not* automatically shared. Promotion is an
operator-authorised workflow that lives outside this directory.

## How to add a new agent

Two paths, depending on who is doing the adding:

**Operator-added (static).** Write `agents/<name>.md` using the
existing files as templates and restart the host. Static agents are
loaded at host startup and remain the source of truth for the four
built-in archetypes.

**Coordinator-proposed (dynamic).** The coordinator drafts the agent
content (same shape as `agents/<name>.md`), computes its sha256, and
runs `queries/propose-agent.sql`. This inserts a `proposed` row in
`agents` and opens a decision of type `approve-agent-promotion`. The
operator resolves the decision; the coordinator then runs
`promote-agent.sql` or `reject-agent.sql`. Constraints:

- The agent is always a `bounded-subagent` on one of the four
  `base_archetype` profiles — never a principal, never user-invocable.
- Specialist specs pin it by `name`/`version`/`content_hash`;
  `select-specialist` fails on any row that is not `promoted`.
- No host restart is needed: `delegate-agent` splices the promoted
  content into the child prompt at delegation time.
- Promoted agents are immutable; revisions are new versions.