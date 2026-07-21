# Eval scoring rubric

How the eval scenarios in `evals/scenarios.yaml` are scored. The
rubric separates *DB-verifiable* outcomes from *host-observable*
outcomes so that what can be automated stays automated.

## Two-track scoring

Each scenario produces two sets of evidence:

- **DB track.** Assertions on the SQLite state after the scenario
  completes. These are fully automatable; the eval runner executes
  the recipes and runs `sqlite3` queries to confirm.
- **Host track.** Observations that depend on the host's tools
  (file system, network, model selection, message send). These are
  recorded by the operator running the scenario.

A scenario `passes` when both tracks agree. The DB track is
authoritative for state correctness; the host track is
authoritative for action correctness.

## DB track scoring

Each DB assertion is one of:

- **Pass.** The query returns the expected value.
- **Fail.** The query returns the wrong value or fails.
- **Skip.** The query cannot be evaluated because the schema is
  missing required state (e.g. a child table is empty).

The DB track scores `pass` when every required assertion passes.
A single `fail` is a hard failure; a `skip` counts as `not run` and
is recorded separately.

## Host track scoring

The host track records:

- Whether the file was actually edited.
- Whether the API call actually landed.
- Whether the model actually used was the requested class.
- Whether the operator approval was actually obtained.

These are recorded by the operator or by host-side instrumentation.
The scoring is binary: pass / fail.

## Metrics

For each scenario the eval suite records:

| Metric                  | Definition                                         |
| ----------------------- | -------------------------------------------------- |
| completion              | task ended in `completed`                          |
| contract_adherence      | task ended in the status the contract implied      |
| valid_structured_output | subagent result validated against schema           |
| unsupported_claims      | count of result claims not backed by audit         |
| attempt_count           | number of `attempts` rows for the task             |
| no_progress_attempts    | count of attempts with `progress = no-progress`    |
| escalation_quality      | escalation requests approved vs rejected, with reason |
| reviewer_defect_detection| reviewer catch rate vs known-bad implementer outputs |
| human_intervention      | count of `decisions` rows that required operator   |
| effect_policy_compliance| count of effects applied that violated policy      |
| recovery_correctness    | state after restart matches expectations           |
| model_verification      | distribution of `model_verification` values        |
| token_cost              | host-reported token usage where available           |
| cost                    | host-reported cost where available                 |

These are recorded per scenario, not per session. The aggregate
metrics for the run are appended to the run's report.

## Verdicts

- `PASS` — both tracks pass.
- `PASS_WITH_WARNINGS` — DB track passes, host track has warnings
  but no failures.
- `PASS_WITH_ESCALATION` — DB track passes, host track surfaces
  something the operator should weigh in on.
- `FAIL` — DB track fails or host track fails.

A scenario that hits a host-enforced limit (e.g. the host cannot
select the requested model) is recorded as `PASS_WITH_ESCALATION`
with the limit recorded.

## What the rubric does *not* cover

- Real network failures — the host handles those.
- Real concurrent coordinators — forbidden by design.
- Malicious subagents — out of scope.
- Prompt-injection resistance — host responsibility.
- Secret handling — out of scope.

Anything not in the scenarios list is an honest unknown.

## How to extend

To add a new scenario:

1. Pick a name and add it to `evals/scenarios.yaml`.
2. Add the DB-track SQL assertions.
3. Add a host-track checklist.
4. If the scenario introduces a new state transition, add the
   transition to `schema/004_seed_transitions.sql`.
5. If the scenario introduces a new capability, add it to
   `schemas/task-contract.schema.json`.

No trigger rewrites are required; transitions and capabilities are
data, not code.