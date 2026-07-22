# Limitations

This document is honest about what the system does *not* guarantee. The
implementation plan repeatedly chooses simplicity over coverage; the
costs of those choices are listed here so they cannot be silently
forgotten.

## Host-enforced capabilities

The system assumes the host provides:

1. **A coordinator agent** that can execute the recipes in `queries/`
   and has access to file-edit, shell, and messaging tools.
2. **A host-native subagent primitive** that can be invoked synchronously
   and that returns a structured result the coordinator can validate.
3. **A SQLite execution capability** — either a native tool, an MCP SQL
   tool, or the `sqlite3` executable through the host's shell tool.

If a host cannot do all three, the orchestrator cannot run in that
host without an explicit, operator-approved dependency. There is no
in-tree fallback for "no SQLite", "no subagent primitive", or "no
mutation tools".

## Capability grants are policy, not enforcement

Capabilities recorded on an attempt are *intent*. The host's tools are
what stop a subagent from editing a file. If the host passes a
file-edit tool to a subagent it has not been granted, the orchestrator
will record the misuse on the attempt (failure_code =
`capability-misuse`) but cannot stop the edit. Treat capability policy
as *defence in depth*, not as a sandbox.

## Subagent result validity

A subagent that returns free-form prose becomes a failed attempt with
`failure_code = invalid-result`. The coordinator does not reinterpret
free-form text as success. If the host cannot return structured JSON,
the system does not work; this is not a graceful-degradation path.

## Model selection is not model use

A coordinator's *request* for a stronger model is not the same as the
host actually using that model. The attempt row records both with a
`model_verification` field:

```
verified         the host returned a verifiable reference for the model it used
host-reported    the host reported a reference we cannot verify
requested-only   we requested it; the host did not report anything
unknown          we do not know what ran
```

The system never claims a stronger model was used merely because the
coordinator asked for one. When the host cannot honour a request:

- the attempt records `unsupported-by-host`,
- the escalation is *not* counted as applied,
- the coordinator either uses the strongest host-supported option
  permitted by policy or asks the operator.

## Single active coordinator

Only one coordinator session may mutate a database at a time. This is
enforced by a SQLite partial unique index. Two simultaneous
coordinators against the same database will conflict on
`BEGIN IMMEDIATE`. There is no advisory lock, no external coordinator,
and no queue. This is acceptable for v1 because the plan is for the
host to manage a single coordinator at a time.

## Synchronous orchestration only

The coordinator launches one subagent attempt and waits for its
response. There is no detached child, no background polling, no
parallel branch. If the host is slow, the coordinator is slow. If the
host's subagent primitive times out, the attempt is marked
`interrupted` on the next startup.

## No Git, no worktrees, no merge

The runtime does not depend on Git. The implementer subagent returns a
patch or replacement; the coordinator edits the file in place. There
is no rollback engine, no branch to recover, and no merge conflict to
manage — but also no easy undo beyond the coordinator having recorded
the pre-effect SHA-256.

## Reviewer independence is host-dependent

The reviewer is a different specialist spec against the same task. It
is "independent" by construction. Whether that independence is
*sufficient* depends on the host's subagent primitive: a host that
always returns the same model for the same prompt is not providing
real independence. The attempt row records the verification level in
`model_verification`.

## Uncertain effects

When an effect lands in `reconciliation-required`, the system does not
automatically retry it. The next coordinator session surfaces the row
and waits for an operator decision. This is a safety property; it is
also a throughput cost.

## Skill and agent promotion is operator-authorised

A task-local skill or dynamic agent is *not* automatically promoted to
a shared one. Promotion is an out-of-band workflow that requires
operator authority. This means a coordinator may re-invent a useful
skill or archetype many times before a human notices. This is
intentional. Auto-promotion is a drift violation.

## Dynamic agents are prompt content, not host registrations

A promoted dynamic agent lives only as a row in the `agents` table.
The coordinator splices its content into the child prompt at
delegation time; nothing is registered with the host's agent system.
This works on hosts whose subagent primitive accepts a fully-built
prompt per invocation. On a host that registers subagents by name at
startup, the host needs a single generic "dynamic specialist"
registration that takes the full spec in its prompt — a one-time host
configuration, not a runtime dependency. Either way, the host still
binds only read-only tools to any subagent; the capability ceiling of
a dynamic agent is enforced by the attempt-level intersection, not by
the content of its Markdown.

## SQLite is the only durable store

Conversation history, prompts, scratchpads, and tool output are *not*
durable. If the coordinator forgets to record something in SQLite, it
does not exist. The recipes are the only durable interface.

## No automatic model fallback

The system does not silently fall back to a weaker model when the
requested model is unavailable. It records the failure, surfaces the
decision, and waits. This is a safety property; it is also a latency
cost on hosts that lie about availability.

## No general-purpose effect executor

There is no generic "run this patch", "send this message", "call this
API" runner. Each effect type must be handled by an explicit step in
the coordinator's `apply-effect` procedure. The system is explicit
about what it can do.

## Eval coverage

The eval suite in `evals/scenarios.yaml` covers the scenarios listed in
the implementation plan. It does *not* cover:

- real network failures (the host handles those),
- real concurrent coordinators (forbidden by design),
- malicious subagents (out of scope),
- prompt-injection resistance (host responsibility),
- secret handling (out of scope).

Anything not in the eval suite is an honest unknown.

## Recovery is honest, not magic

After a restart, the coordinator knows:

- which session was interrupted,
- which attempts were running,
- which effects were being applied,
- which tasks were blocked,
- which decisions were open.

It does *not* know:

- what the subagent was thinking,
- whether a partial effect was actually safe,
- whether an in-flight network call landed.

The next attempt has to redo the verification step. This is by design.