This page documents the two automation spines that surround every change in this repository: the **local CI gate** (`scripts/local_ci.sh`) that answers "is CI green?" without burning GitHub Actions budget, and the **SpecKit agent workflows** (`.specify/` + `.kimi-code/skills/`) that drive an AI agent from a one-line request through specification, planning, test-first implementation, and merge. The two are not independent — the local gate is the verification surface the agent workflows lean on, and both are governed by the fleet rules in `AGENTS.md`. By the end you will understand how a change is specified, gated, verified, and merged without ever trusting a red check that never ran.

Sources: [local_ci.sh](scripts/local_ci.sh#L1-L12), [AGENTS.md](AGENTS.md#L153-L215)

## Why Local CI Exists

The private repositories in this fleet have **no GitHub Actions budget**, so every `ci` run terminates in roughly three seconds with zero steps executed. A red check under those conditions is noise, not signal — it tells you nothing about the code. The local runner exists to make "is CI green?" a question with a real answer by executing the *same* gate on the operator's own machine. Its defining design decision is that it **does not duplicate the workflow**: it reads `.github/workflows/*` at run time, selects the workflow that would run for the simulated event, and executes its jobs and steps in order, so editing the workflow changes the local run with no second copy to drift from. The canonical copy of the script lives in `arrrrny/forklift`, and this repository carries it verbatim.

Sources: [local_ci.sh](scripts/local_ci.sh#L1-L12), [AGENTS.md](AGENTS.md#L153-L173)

## How the Local Runner Stays Faithful

The script is a thin Bash wrapper that resolves the repository root and then `exec`s an embedded Python 3 program through a heredoc, so there is a single file to copy and no interpreter bootstrap to manage. Root resolution prefers an explicit `LOCAL_CI_ROOT`, then `git rev-parse --show-toplevel`, then a sibling `.github/workflows` directory, falling back to the script's own location. The Python program embeds a small indentation-based **YAML subset reader** — mappings, sequences, flow lists/maps, block scalars, quoted and plain scalars, comments — that is deliberately not a full YAML implementation and raises `YamlError` with a line number rather than guessing at anything it cannot parse.

```mermaid
flowchart TD
    A["./scripts/local_ci.sh [flags]"] --> B["Resolve repo root<br/>LOCAL_CI_ROOT / git / ../.github/workflows"]
    B --> C["exec python3 (embedded heredoc)"]
    C --> D["main(): parse --event/--job/--workflow/--plan/--list/--strict"]
    D --> E["workflow_files() → pick_workflow(event)"]
    E --> F["parse_workflow() via YAML subset reader"]
    F --> G["Runner.run(): expand matrix, run jobs in order"]
    G --> H["Per step: run_step / run_uses / apt_step"]
    H --> I{"exit code == 0?"}
    I -->|yes| J["✓ ran"]
    I -->|no| K{"every path gitignored/untracked?"}
    K -->|yes, not --strict| L["⚠ LOCAL ONLY"]
    K -->|no| M{"continue-on-error?"}
    M -->|yes| N["⚠ advisory"]
    M -->|no| O["✗ failed"]
    J & L & N & O --> P["summary() + exit 0/1"]
```

Workflow selection is itself a small act of pattern recognition. `pick_workflow` keeps only workflows whose triggers include the simulated event, then prefers a **gate-looking** name (`ci`, `test`, `build`, `lint`, `analyze`, `dart`, `flutter`, …) and rejects **automation-looking** names (`claude`, `codex`, `review`, `label`, `release`, `publish`, `bot`, …) so that running the gate locally never accidentally invokes a bot or publishes a release. When no workflow matches the event it falls back to the first workflow with any trigger and says so in a printed note.

Sources: [local_ci.sh](scripts/local_ci.sh#L60-L120), [local_ci.sh](scripts/local_ci.sh#L1952-L2015)

## The Gate It Reproduces

This repository's workflow is a single `dart` job on `ubuntu-latest`, triggered on pushes to `master` and on every pull request. The job checks out the companion repo, checks out the sibling `zuraffa` core into `zuraffa-core`, rewrites the `pubspec.yaml` override path to point at that checkout, installs the Dart SDK, and then runs the four verification steps that constitute the gate. The local runner reproduces the step *set* exactly; only the platform differs.

| # | Step | Local treatment |
|---|------|-----------------|
| 1 | Checkout companion repo | `actions/checkout` → no-op (noted) |
| 2 | Checkout core zuraffa → `zuraffa-core` | `actions/checkout` → no-op (noted) |
| 3 | `sed` override `pubspec.yaml` path | `run` → executed |
| 4 | Install Dart SDK (`setup-dart`, `stable`) | toolchain **version assertion** against local `dart` |
| 5 | `dart pub get` | `run` → executed |
| 6 | `dart format --set-exit-if-changed lib test` | `run` → executed |
| 7 | `dart analyze lib test` | `run` → executed |
| 8 | `dart test` | `run` → executed |

Sources: [ci.yml](.github/workflows/ci.yml#L1-L40), [local_ci.sh](scripts/local_ci.sh#L974-L992)

## Running the Gate: Command Reference

The command surface is intentionally small and mirrors the questions an operator actually asks. The default invocation runs every job of the `pull_request` workflow; the inspection flags let you see what *would* run without running it.

| Flag | Effect |
|------|--------|
| *(none)* | Run every job of the `pull_request` workflow, in order |
| `--plan` / `--dry-run` | Print every step that would run; execute nothing |
| `--list` | List workflows, their triggers, and their jobs |
| `--job <id>` | Run a single job by its job id |
| `--event <name>` | Simulate the workflow for a given event (default `pull_request`) |
| `--workflow <path>` | Force a specific workflow file instead of auto-selecting |
| `--keep-going` | Do not stop at the first failure |
| `-v` / `--verbose` | Echo each command before running it |
| `--allow-outside-clone` | Also run steps that would `git clone` over an existing sibling checkout |
| `--strict` | Count local-only failures as real CI failures |
| `-h` / `--help` | Print the embedded documentation |

The exit status is the contract the agent workflows and the forklift pool rely on: `0` when every executed step passed, `1` otherwise (and `2` for argument or environment errors such as "no `.github/workflows` in this repo").

Sources: [local_ci.sh](scripts/local_ci.sh#L14-L24), [local_ci.sh](scripts/local_ci.sh#L2032-L2094), [local_ci.sh](scripts/local_ci.sh#L57-L58)

## What It Cannot Reproduce — and Says So

The runner's honesty is a feature: anything it cannot faithfully reproduce is **printed on startup or at the step**, never silently guessed. A step that needs GitHub context is skipped with the reason shown rather than run against a fabricated value. Secrets are the one context an operator can supply for real, and when supplied they are masked to `***` in both echoed and captured output exactly as GitHub masks them in a run log.

| Dimension | In CI | Locally |
|-----------|-------|---------|
| Platform | `ubuntu-latest` (Linux) | Local host (macOS); `apt-get install` → local **presence probe** via `APT_EQUIVALENTS` |
| GitHub context (`secrets`/`inputs`/`vars`/`steps`/`needs`/`github.event`) | Resolved by the runner | Step **SKIPPED** with the reason printed |
| Secrets | From the GitHub store | `LOCAL_CI_SECRET_<NAME>=…` or `LOCAL_CI_SECRETS="<NAME>,…"`; names reported, values masked to `***` |
| `uses:` actions | Executed | Toolchain setups → **version assertion**; checkout/cache/artifact → noted no-op; anything else → skipped by name |
| `container:` jobs | Run in the image | Run on the host toolchain (noted) |
| `strategy.matrix` | Expanded by GitHub | Cross product; `include` merges, `exclude` drops |
| `continue-on-error: true` | Advisory | Advisory, step- and job-level |
| `cargo … --target <triple>` | Builds for the target | Uses a local rustup toolchain carrying **every** target's stdlib, else **SKIPPED** with `rustup target add …` |
| Untracked/gitignored paths | Absent (clean checkout) | Seen by whole-tree commands → reported **LOCAL-ONLY**, not a CI failure |

A missing local tool is treated as a *toolchain* failure (the step would fail in CI too), whereas a mere version mismatch is advisory. The `apt_step` path maps each Debian package to a macOS presence check and explicitly flags any package it has no mapping for, rather than passing it blindly.

Sources: [local_ci.sh](scripts/local_ci.sh#L26-L55), [local_ci.sh](scripts/local_ci.sh#L1481-L1600), [local_ci.sh](scripts/local_ci.sh#L1690-L1714)

## Reading the Verdict

Every run ends with a `summary()` that tallies the outcome into seven buckets — ran, checked/pinned, targets verified, skipped, advisory, local-only, and failed — and then prints each failed, local-only, advisory, and skipped entry by name. The **local-only** bucket is the subtle one: a step that fails while naming only gitignored or untracked paths (regenerated directories like `build/` or `.dart_tool/` are excluded as noise) cannot fail in CI's clean checkout, so it is reported loudly as local-only and does not redden the gate unless `--strict` is passed. This keeps the signal clean: a genuine formatting, analysis, or test failure fails; an artifact of the dirty local tree does not.

Sources: [local_ci.sh](scripts/local_ci.sh#L1399-L1409), [local_ci.sh](scripts/local_ci.sh#L1666-L1687), [local_ci.sh](scripts/local_ci.sh#L1717-L1740)

## The SpecKit Agent Workflow: The Full SDD Cycle

Where the local runner is the *verification* spine, SpecKit is the *authoring* spine. The project is initialized for the **kimi** integration (`script: sh`, `invoke_separator: "-"`, spec-kit `0.12.8`), with sequential feature numbering and AI skills enabled. The integration materializes each core command as a `SKILL.md` under `.kimi-code/skills/<name>/`, and the bundled `speckit` workflow defines the canonical **specify → plan → tasks → implement** cycle with human review gates between the stages. Each gate is typed `gate` with `approve`/`reject` options and `on_reject: abort`, so a rejected spec or plan halts the cycle rather than auto-advancing.

```mermaid
flowchart LR
    subgraph Core["Core SDD Cycle — speckit/workflow.yml"]
        S["speckit.specify"] --> G1{"review-spec<br/>gate"}
        G1 -->|reject| X["abort"]
        G1 -->|approve| P["speckit.plan"]
        P --> G2{"review-plan<br/>gate"}
        G2 -->|reject| X
        G2 -->|approve| T["speckit.tasks"]
        T --> I["speckit.implement"]
    end
    S -. before_specify .-> GITF["git.feature<br/>(mandatory)"]
    T -. after_tasks .-> TDDL["tdd.plan<br/>(optional)"]
    I -. before_implement .-> GYM["gym.gate<br/>(optional)"]
    I -. before_implement .-> TDDR["tdd.run<br/>(MANDATORY)"]
    I -. after_implement .-> TDDV["tdd.verify<br/>(optional)"]
```

The cycle requires spec-kit `>=0.8.5` (the first release with engine-side resolution of the `integration: "auto"` default) and runs against whatever integration the project was initialized with, not a closed set. The workflow is registered in the workflow registry as a bundled `1.0.0` workflow named "Full SDD Cycle".

Sources: [integration.json](.specify/integration.json#L1-L15), [init-options.json](.specify/init-options.json#L1-L9), [workflow.yml](.specify/workflows/speckit/workflow.yml#L1-L78), [workflow-registry.json](.specify/workflows/workflow-registry.json#L1-L13)

## The Skill and Extension Model

SpecKit's behavior is layered: a small **core** (specify, plan, tasks, implement, clarify, analyze, checklist, constitution, converge, taskstoissues) plus seven installed **extensions** that each contribute commands and lifecycle hooks. The kimi integration manifest pins the ten core skills by SHA-256, and the extension registry records each extension's version, source, manifest hash, enabled flag, priority, and the exact commands it registered for kimi. This registry is the source of truth for "what can this agent do right now," and the per-command `SKILL.md` files are what the agent actually reads at dispatch time.

| Extension | Version | Commands | Role |
|-----------|---------|----------|------|
| `git` | 1.0.0 | feature, validate, remote, initialize, commit | Branch creation + auto-commit around every stage |
| `tdd` | 1.1.2 | setup, plan, run, verify | Red-green-refactor loop with recorded evidence |
| `gym` | 1.0.0 | init, run, warmup, gate, drop | Operator "forging" + an enforceable gate |
| `bug` | 1.1.0 | assess, issue, fetch, fix, pr, test | Bug triage → fix → PR workflow |
| `chore` | 1.0.0 | assess, issue, fetch, implement, pr | Maintenance-chore workflow |
| `gh-triage` | 1.2.0 | triage, feature | Classify open issues and delegate |
| `spec-stats` | 1.2.0 | report, open, not-green, reconcile, runs | Portfolio dashboard + on-demand views |

Sources: [kimi.manifest.json](.specify/integrations/kimi.manifest.json#L1-L17), [.registry](.specify/extensions/.registry#L1-L128), [extensions.yml](.specify/extensions.yml#L1-L10)

## The Hook System: How Extensions Wrap the Core Cycle

The glue between the core cycle and the extensions is the **hook system** in `.specify/extensions.yml`. Each core command declares `before_<command>` and `after_<command>` hook lists; every hook names an `extension`, a `command`, an `enabled` flag, an `optional` flag, a `priority`, a `prompt`, and a `condition`. When a skill runs, its Pre-Execution Checks read this file, drop hooks with `enabled: false`, skip any hook carrying a non-empty `condition` (leaving evaluation to the HookExecutor), and translate the dotted command id into a slash command by replacing dots with hyphens (`speckit.git.commit` → `/skill:speckit-git-commit`). The distinction that matters most is **optional vs mandatory**: an optional hook prints its offer and continues, while a mandatory hook (`optional: false`) emits an `EXECUTE_COMMAND:` directive the agent *must* invoke and wait on before proceeding.

| Phase | Command | Optional | Effect |
|-------|---------|----------|--------|
| `before_implement` | `gym.gate` | yes | Block implementation until the operator clears the GYM gate |
| `before_implement` | `tdd.run` | **no (mandatory)** | Drive behavior tasks through red-green-refactor first |
| `before_implement` | `git.commit` | yes | Auto-commit outstanding changes |
| `after_tasks` | `tdd.plan` | yes | Derive `tdd/test-list.md` and reorder `tasks.md` test-first |
| `after_tasks` | `git.commit` | yes | Auto-commit task changes |
| `after_implement` | `tdd.verify` | yes | Audit TDD discipline and test strength |
| `after_implement` | `git.commit` | yes | Auto-commit implementation changes |

The TDD extension deliberately makes `tdd.run` **non-optional**: spec-kit only waits for a hook whose `optional` flag is false, and an optional pre-hook would let `/speckit.implement` write the whole feature in one run — the exact failure the hook exists to prevent. The git extension, by contrast, wraps essentially every stage with an (optional) `git.commit` and uses mandatory hooks only for `git.initialize` (before constitution) and `git.feature` (before specify), so branch creation is guaranteed while commits remain the operator's choice.

Sources: [extensions.yml](.specify/extensions.yml#L11-L75), [speckit-specify/SKILL.md](.kimi-code/skills/speckit-specify/SKILL.md#L19-L53), [speckit-implement/SKILL.md](.kimi-code/skills/speckit-implement/SKILL.md#L19-L53), [tdd/extension.yml](.specify/extensions/tdd/extension.yml#L35-L54), [git/extension.yml](.specify/extensions/git/extension.yml#L42-L130)

## The Quality Gates Before Implementation: GYM and TDD

Two extensions converge on the single most important moment in the cycle — the transition into `speckit.implement`. The **GYM** extension is an operator-forging system: `gym.run` executes warmup reps and graded exercises and writes `gym/.gate` as `open` or `closed`, and `gym.gate` is the host-enforcement surface that prints `open`/`closed` and exits `0`/`1`. Bound as the optional `before_implement` hook, it lets an operator demand that a human clear the gate before any implementation begins; with no curriculum defined the runner treats the gate as open. The **TDD** extension drives the actual red-green-refactor loop one behavior at a time from a per-feature `tdd/test-list.md`, recording red and green evidence in `tdd/cycle-log.md` and ticking off `tasks.md` as each behavior completes, so that `speckit.implement` is left to cover only the work that is *not* a behavior change. After implementation, `tdd.verify` audits the result from cold context — test-first evidence in git history, a test-smell rubric, mutation testing, and acceptance-criteria coverage.

Sources: [gym/extension.yml](.specify/extensions/gym/extension.yml#L1-L64), [speckit.gym.gate.md](.specify/extensions/gym/commands/speckit.gym.gate.md#L1-L25), [speckit.gym.run.md](.specify/extensions/gym/commands/speckit.gym.run.md#L1-L30), [tdd/extension.yml](.specify/extensions/tdd/extension.yml#L20-L54)

## The Entry Point: Triage and Delegation

Work does not always begin with a fresh feature description. The `gh-triage` extension is the front door for existing GitHub issues: `speckit.gh-triage.triage` fetches open issues, classifies each as **bug**, **feature**, or **chore**, labels it, and then **delegates** to the correct extension with a per-kind artifact root — bugs to `bug.fetch` + `bug.assess` (artifacts under `.specify/bugs/`), chores to `chore.fetch` + `chore.assess` (under `.specify/chores/`), and features to the core `speckit.specify`. It requires both `gh` and `jq` (the triage engine parses all GitHub JSON with `jq`), and it can optionally file a feature issue and auto-run `speckit.specify` to turn it into a spec. This is the mechanism that keeps the bug, chore, and feature lanes from each re-implementing issue intake.

```mermaid
flowchart TD
    ISSUE["Open GitHub issue"] --> TRI["speckit.gh-triage.triage<br/>(classify + label)"]
    TRI -->|bug| BUG["bug.fetch → bug.assess → bug.fix → bug.test → bug.pr"]
    TRI -->|chore| CHO["chore.fetch → chore.assess → chore.implement → chore.pr"]
    TRI -->|feature| FEAT["speckit.specify → plan → tasks → implement"]
```

Sources: [gh-triage/extension.yml](.specify/extensions/gh-triage/extension.yml#L1-L68), [bug/extension.yml](.specify/extensions/bug/extension.yml#L25-L50), [chore/extension.yml](.specify/extensions/chore/extension.yml#L19-L41)

## How It All Connects

The two spines meet at verification and merge. An agent session (Kimi reading `.kimi-code/skills/`) triages or specifies work, passes it through the GYM gate and the mandatory TDD loop, and implements it; the change is then validated by `scripts/local_ci.sh`, which is the real "is CI green?" signal. From there the **forklift pool** owns the pull request through a fixed three-task chain — review, apply-fixes, merge — and no PR is ever merged by hand. The **misfire rule** in `AGENTS.md` is the hard backstop: on the first test failure, compile error, or crash the agent stops, reports the issue upstream, continues with a documented workaround, and links the issue in a code comment. Together these make the local gate, the agent workflows, and the fleet rules a single closed loop rather than three disconnected tools.

```mermaid
flowchart TB
    subgraph AGENT["Agent session — Kimi + .kimi-code/skills"]
        TRIAGE["gh-triage"] --> SPEC["specify → plan → tasks"]
        SPEC --> GATES["gym gate + mandatory tdd loop"]
        GATES --> IMPL["implement"]
    end
    IMPL --> LOCALCI["scripts/local_ci.sh"]
    LOCALCI --> POOL["forklift pool: review → apply-fixes → merge"]
    POOL --> MERGE["Merge PR (done)"]
    IMPL -. first misfire .-> AGENTS["AGENTS.md misfire rule: stop, report, workaround, comment"]
```

Sources: [AGENTS.md](AGENTS.md#L19-L37), [AGENTS.md](AGENTS.md#L39-L81), [local_ci.sh](scripts/local_ci.sh#L1-L12)

## Troubleshooting Guide

| Symptom | Likely cause | Resolution |
|---------|--------------|------------|
| `local_ci.sh: no .github/workflows in this repo` | Run from the wrong root | Set `LOCAL_CI_ROOT` or run inside the checkout |
| A step is `SKIP`ped citing GitHub context | The step reads `secrets`/`inputs`/`vars`/`github.event` | Supply real secrets via `LOCAL_CI_SECRET_<NAME>` or accept the skip |
| `⚠ local <tool> is … workflow pins …` | Local SDK differs from CI's pin | Advisory only; align the tool to match CI exactly |
| A failure is reported `LOCAL ONLY` | It names only gitignored/untracked paths | Expected on a dirty tree; pass `--strict` to count it |
| `rustup target add <target>` appears | No local toolchain carries the cross target | Add the target, or accept the skip (host fact, not a repo failure) |
| Agent skipped the TDD loop at implement | `tdd.run` hook disabled or condition-gated | It is mandatory by default; re-enable in `extensions.yml` |
| A pre-hook offer printed but work continued | The hook is `optional: true` | Expected; mandatory hooks emit `EXECUTE_COMMAND:` and block |

Sources: [local_ci.sh](scripts/local_ci.sh#L26-L55), [local_ci.sh](scripts/local_ci.sh#L1399-L1409), [extensions.yml](.specify/extensions.yml#L11-L39), [speckit-implement/SKILL.md](.kimi-code/skills/speckit-implement/SKILL.md#L19-L53)

## Where to Go Next

Having seen how changes are gated and orchestrated, continue with the quality-gate and publishing context that surrounds this loop: [Golden and Regression Testing Strategies](20-golden-and-regression-testing-strategies) explains the test layer that `dart test` exercises, and [Fleet Mono-Versioning and Publishing Conventions](22-fleet-mono-versioning-and-publishing-conventions) covers what happens to a merged change at release time. To understand the artifact the agent is actually generating against, see [The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline).