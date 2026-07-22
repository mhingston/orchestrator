# Architecture

## Substrate

The system is built on four components and nothing else:

1. **A coordinator agent** with the host's durable-write and mutation tools.
2. **Host-native subagents** invoked through the host's existing agent
   primitive (no adapter, no wrapper).
3. **A SQLite database** holding tasks, attempts, escalations, decisions,
   effects, and events.
4. **Agent skills** (Markdown) that read and update that state through the
   host's existing SQLite or shell tooling.

There is no orchestrator runtime, no driver, no harness adapter, no MCP
orchestration server, no Git workflow, no per-agent workspace manager.

## Diagram

```text
Operator
   |
   v
Coordinator agent
   |
   +-- orchestration skills  (contract-task, decompose-task,
   |                          select-specialist, delegate-agent,
   |                          evaluate-result, route-outcome,
   |                          apply-effect, verify-result,
   |                          reconcile-state)
   |
   +-- SQLite state ledger    (schema/ + queries/)
   |
   +-- host-native subagents  (investigator, planner, implementer,
   |                           reviewer, task-local specialist)
   |
   +-- coordinator-owned tools  (file edit, shell, messaging,
                                  ticket APIs, effect apply)
```

## Responsibility split

| Component      | Responsibility                                                        |
| -------------- | --------------------------------------------------------------------- |
| Coordinator    | owns task, contracts, decomposition, specialist selection, retries, escalation decisions, effect application, verification routing, completion |
| Subagents      | bounded reasoning; structured result back to the coordinator           |
| Agent skills   | reusable procedures and decision policies                             |
| SQLite         | durable identity, state, policy, attempts, decisions, effects, audit  |
| Host           | native subagent invocation and optional model/tool controls            |
| Operator       | resolves human decisions; approves destructive actions                |

## Why no application layer

Adding a coordinator application would:

- duplicate the host's subagent primitive behind an adapter,
- introduce a second source of truth (the runtime) alongside SQLite,
- require its own lifecycle, restart, observability, and version story,
- give subagents a new mutable surface to attack.

The plan forbids this. Instead, the *portable* surface is:

- the schema,
- the SQL transition tables and triggers,
- the canonical transaction recipes,
- the JSON result contracts,
- the skills,
- the agent archetypes.

The *non-portable* surface — how the coordinator invokes a subagent in
practice — stays host-native.

## Why no Git or workspace plumbing

The host's tools already let the coordinator edit a file in place. Wrapping
that in branches, clones, worktrees, leases, and merge bots adds:

- a parallel state machine that must be kept in sync with SQLite,
- non-deterministic merges that complicate reviewer verification,
- a brand new failure mode (merge conflict) that the orchestrator would
  then have to recover from.

Instead:

1. The implementer subagent returns a *patch or replacement proposal* —
   structured data, not a side effect.
2. The coordinator records the effect with a SHA-256 precondition on the
   target.
3. The coordinator edits the current file.
4. The coordinator records the after-state hash.
5. The coordinator runs verification.
6. The reviewer inspects the *current* state, not a phantom branch.

A failed review produces another repair proposal against current state.

## Why only one active coordinator

A SQLite partial unique index on `coordinator_sessions(status)` enforces
exactly one active session. This is the smallest possible multi-writer
guard for a single-file database. Anything fancier (advisory locks,
external coordination services) is out of scope for v1 and would itself
be an application layer.

## Synchronous orchestration in v1

The coordinator launches one subagent attempt and waits for its response
before routing the next step. There is no detached child, no polling loop,
no resumable child session. If the coordinator is restarted mid-attempt:

1. The new session marks the old one `interrupted`.
2. The old attempt is marked `interrupted`.
3. Any effect in `applying` is moved to `reconciliation-required`.
4. No automatic retry.

Parallel branches can be added later, *only* if the host can return all
results within the coordinator's active execution. They are explicitly
out of scope for the first build.

## State model (summary)

Full state model lives in `docs/state-model.md`. Short version:

- A **task** is a contract-bound unit of work with a status and a version.
- An **attempt** is a single subagent invocation with a frozen specialist
  spec and a frozen capability set.
- An **escalation** is a subagent request that only the coordinator can
  decide.
- A **decision** is an open question the coordinator has routed to the
  operator.
- An **effect** is a proposed mutation with a prepare/apply/observe
  lifecycle.
- An **event** is an append-only audit row for every accepted state
  change.

All transitions are validated against data-driven transition tables;
triggers abort invalid transitions before they reach the table.

## Capability model (summary)

The vocabulary is:

```
context.read
agent.delegate
effect.propose
effect.apply
result.submit
task.complete
decision.request
model.escalation.request
capability.escalation.request
skill.propose
skill.promote
agent.propose
agent.promote
```

Granted capabilities are the intersection of:

- root policy (in `root_policy.policy_json`),
- task policy (`tasks.contract_json.permitted_capabilities`),
- specialist request (`attempts.requested_capabilities_json`).

The attempt row persists *requested*, *granted*, and *denied* sets with
denial reason. The coordinator inspects the delta before invoking.

No subagent ever holds `effect.apply`, `task.complete`, `agent.delegate`,
`skill.promote`, or `agent.promote`.

## Model policy

Ordered classes:

```
economy < standard < strong-reasoning < frontier
```

Every task has `initial_class`, `ceiling_class`, and `max_escalations`.
Every attempt records what was *requested* and what was *observed* with a
`model_verification` field. The host's capability, not the coordinator's
request, is what determines what actually ran.

## Specialist lifecycle

A specialist is a *task-local* configuration:

```
archetype + selected skills + immutable task contract + bounded policy
```

It is persisted on the attempt. It does not become a persistent role. To
make a durable skill or specialist profile, the operator runs a separate
authorised promotion flow — and only the operator can authorise it.

The `archetype` is normally one of the four built-ins. It can also be a
*dynamic agent*: a coordinator-proposed, operator-promoted row in the
`agents` table, pinned on the spec by `name`/`version`/`content_hash`.
A dynamic agent is always a `bounded-subagent` built on one of the four
base archetypes, never a principal, and never user-invocable — it only
exists as prompt content spliced into a delegation. Because the
coordinator builds every child prompt dynamically, no host reload is
needed to use one.