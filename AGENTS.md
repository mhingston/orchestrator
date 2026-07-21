# AGENTS.md

Working agreement for any agent (human or AI) operating inside
this repository. The detailed authority split, tool binding, and
prohibitions live in each agent's definition under `agents/`.

## Read this first

If you are operating as an agent in this system, read **your
agent definition** before doing anything else:

| You are…         | Read…                          | Then read…                        |
| ---------------- | ------------------------------ | --------------------------------- |
| the coordinator  | `agents/coordinator.md`        | `skills/orchestrate-work/SKILL.md` |
| an investigator  | `agents/investigator.md`       | `skills/investigator/SKILL.md`    |
| a planner        | `agents/planner.md`            | `skills/planner/SKILL.md`         |
| an implementer   | `agents/implementer.md`        | `skills/implementer/SKILL.md`     |
| a reviewer       | `agents/reviewer.md`           | `skills/reviewer/SKILL.md`        |

The agent file declares *who you are*. The skill file declares
*what you do*. Do not invent policy from this file — both the
binding commitments and the prohibitions are repeated in the
relevant agent definition.

## Agents vs skills

Two distinct kinds of artifact live here:

- **`agents/<name>.md`** — system prompt, tool binding, capability
  set, output contract, prohibitions. The host instantiates the
  agent by reading this file.
- **`skills/<name>/SKILL.md`** — the procedure the agent follows
  for a specific situation. Skills do not own state. The
  coordinator composes narrower skills; archetype skills are
  standalone.

Adding a new agent type means one file in `agents/` and one
under `skills/<name>/`. Adding a new procedure means a skill file
plus an entry in the relevant agent's "required reading" list.

## If you are a subagent

Stop and return a structured result. The coordinator is the only
principal that writes SQLite, applies effects, or delegates. Your
output contract is one of:

- `schemas/attempt-result.schema.json` (investigator / planner /
  implementer),
- `schemas/reviewer-result.schema.json` (reviewer).

Free-form prose is not a valid result. If the host returns
prose, the coordinator records `failure_code = invalid-result`
and the attempt is treated as failed.

## If you are the coordinator

You hold the task outcome. Your recipes are in `queries/`, your
result contracts in `schemas/`. Bind parameters; do not
interpolate untrusted values into SQL strings. Drift is caught
atomically by the `recipe_check` sentinel — if a recipe fails
with `must_succeed` constraint violation, your `expected_version`
was stale; re-read the task before deciding what to do next.

## Where to find what

| Want to know…                            | Read…                          |
| ---------------------------------------- | ------------------------------ |
| who an agent is                          | `agents/<name>.md`             |
| what an agent does                       | `skills/<name>/SKILL.md`       |
| how durable state changes                | `queries/<recipe>.sql`         |
| what the contracts look like             | `schemas/<contract>.json`      |
| how dynamic skills are proposed/promoted | `queries/propose-skill.sql`, `queries/promote-skill.sql`, `queries/reject-skill.sql` |
| the four components and why there's no 5th | `docs/architecture.md`        |
| every table, transition, and trigger     | `docs/state-model.md`          |
| the coordinator workflow step by step    | `docs/operating-guide.md`      |
| what the system deliberately does *not* do | `docs/limitations.md`        |
| the Section 27 traceability matrix       | `COMPLETION_REPORT.md`         |