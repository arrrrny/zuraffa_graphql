This page explains the two rules that govern every release of `zuraffa_graphql`: **mono-versioning** (every package in the Zuraffa fleet ships at one shared version number) and the **fixed publishing conventions** that turn a version bump into a pub.dev release. It is written for developers who have never cut a fleet release before — every term (lockfile, dry-run, pana) is defined where it first appears, and every rule is traced to the file that enforces it.

Sources: [PUBLISH.md](PUBLISH.md#L1-L25), [AGENTS.md](AGENTS.md#L239-L279)

## One Fleet, One Version

The foundational concept is **mono-versioning**: the Zuraffa core package and its dozen companion packages — observability, session, storage, graphql, minio, tui, ffi, vendure, flutter, inappwebview, ocr, and purchase — all share a single version number, currently **7.6.1**. There is no such thing as "graphql 7.6.1 with core 7.5.0"; the fleet moves as one organism, and the whole family ships at one version. This is why the changelog entries for 7.2.0 through 7.6.1 all read as "mono-version fleet alignment" rather than describing isolated package changes. The policy is stated in one sentence at the bottom of the publish guide: *every package in the zuraffa fleet shares one version number*.

Sources: [CHANGELOG.md](CHANGELOG.md#L1-L43), [PUBLISH.md](PUBLISH.md#L24-L25), [pubspec.yaml](pubspec.yaml#L1-L3)

The mechanism that enforces this is a single script in the core repository. You never hand-edit twelve `pubspec.yaml` files; you run `../zuraffa/scripts/update_fleet.sh <version>` once, and it propagates the new version across the fleet. The diagram below shows what that one command touches in this repository — read it as "one lever, four surfaces": the package's own version, its dependency constraint on the core, the install guide in the README, and the changelog entry.

```mermaid
graph TD
    U["update_fleet.sh &lt;version&gt;"] --> V["pubspec.yaml — version: &lt;version&gt;"]
    U --> C["pubspec.yaml — zuraffa: ^&lt;version&gt;"]
    U --> R["README.md — install guide"]
    U --> L["CHANGELOG.md — release entry"]
    V --> F["The whole fleet: core + 12 companions, all at &lt;version&gt;"]
    C --> F
    R --> F
    L --> F
```

Sources: [PUBLISH.md](PUBLISH.md#L24-L25), [CHANGELOG.md](CHANGELOG.md#L31-L35)

Two obligations ride along with the bump, and both are hard requirements of the policy. First, the install guide in this repo's `README.md` **must** be updated to the release version in the same change — no old version constraints may linger in install snippets. Second, the dependency constraint on `zuraffa` itself must move to `^<version>` in the same bump. A bump that updates the version number but leaves a stale `^7.3.0` constraint behind is an incomplete release, because the next machine that resolves dependencies gets a different package than the one you just cut.

Sources: [PUBLISH.md](PUBLISH.md#L24-L25), [CHANGELOG.md](CHANGELOG.md#L33-L35)

## Anatomy of a Fleet Version Bump

A fleet bump is not a free-form edit — it touches a predictable set of files, and the commit that carries it is recognizable at a glance. The table below maps each surface to the change it receives; the right column shows the live 7.6.1 state so you can see what "done" looks like.

| Surface | What the bump writes | Live state at 7.6.1 |
|---|---|---|
| `pubspec.yaml` — own version | `version: <version>` | `version: 7.6.1` |
| `pubspec.yaml` — core constraint | `zuraffa: ^<version>` | `zuraffa: ^7.6.1` |
| `pubspec.yaml` — xml override | fleet-wide pin, unchanged by the bump | `xml: 7.1.0` |
| `README.md` — install guide | refreshed to the release version | requires `zuraffa: ^7.6.1` |
| `CHANGELOG.md` | new dated release entry, prepended | `## 7.6.1 - 2026-11-20` |

Sources: [pubspec.yaml](pubspec.yaml#L1-L27), [README.md](README.md#L37-L43), [CHANGELOG.md](CHANGELOG.md#L1-L3)

The commit message follows **Conventional Commits** with a fleet scope, and the mono-version alignment has its own canonical form: `chore(fleet): mono-version alignment to <version>`. The commit body restates exactly what the script touched — versions, the `^<version>` constraint, the xml override, README install guides, and the changelog — which makes the release history auditable without opening a single file. Other fleet-scoped forms you will meet in the history are `build(fleet):` for structural packaging changes and `fix(fleet):` for post-upgrade corrections.

Sources: [CHANGELOG.md](CHANGELOG.md#L1-L43)

The `xml: 7.1.0` override deserves a note because it is the *only* override that survives. It is a fleet-wide policy pin: some dependency graphs still transitively pull the abandoned `minio` package (which wants xml 6.x), and the override forces the latest xml so those graphs resolve cleanly. It is not a development convenience and it is never removed at release time.

Sources: [pubspec.yaml](pubspec.yaml#L24-L27)

## The Six-Step Publish Sequence

Publishing is a fixed six-step sequence, and the guide is explicit that there is **nothing to remove beforehand**. Older versions of this repo carried a `dependency_overrides:` block pointing `zuraffa` at a local core checkout (`../zuraffa`); that block was removed for good, and the published core version now resolves the dependency on its own. Nothing to strip before publishing, nothing to restore afterwards. The flowchart below is the entire release path — each step must pass before the next begins.

```mermaid
flowchart LR
    A["1. Bump version in pubspec.yaml"] --> B["2. Add CHANGELOG.md entry"]
    B --> C["3. dart pub get"]
    C --> D["4. dart format --set-exit-if-changed . && dart analyze && dart test"]
    D --> E["5. dart pub publish --dry-run — no errors"]
    E --> F["6. dart pub publish"]
```

Sources: [PUBLISH.md](PUBLISH.md#L5-L19)

Two steps carry more weight than they appear to. Step 4 is the same gate CI runs — formatting, analysis, and the full test suite — so a release can never be green locally and red in the pipeline. Step 5 is the **dry-run**: `dart pub publish --dry-run` validates the package shape (files, metadata, changelog presence) exactly as the real publish would, and it *must report no errors* before you proceed. The package is published to pub.dev under the **zuraffa.com publisher**, which is the verified publisher identity for the whole fleet.

Sources: [PUBLISH.md](PUBLISH.md#L3-L19), [.github/workflows/ci.yml](.github/workflows/ci.yml#L29-L39)

One historical wrinkle is worth knowing so it does not confuse you: the CI workflow still contains a `sed` step that repoints a `path: ../zuraffa` override at the CI core checkout. Since the override no longer exists in `pubspec.yaml`, that step is now vestigial — it matches nothing and changes nothing. CI still checks out the core into `zuraffa-core` and runs `dart pub get`, `dart format`, `dart analyze`, and `dart test` against the hosted constraint.

Sources: [.github/workflows/ci.yml](.github/workflows/ci.yml#L15-L39), [pubspec.yaml](pubspec.yaml#L24-L27)

## The Lockfile Is What Ships

The most important rule in this entire page is a fleet-wide hard rule: **publishing without a dependency bump is a no-op**. The reasoning is precise — the lockfile (`pubspec.lock`) is what actually ships. A `pubspec.yaml` declaring `^7.3.8` next to a resolved `7.4.2` only guarantees that the *next* machine resolves to something else, so the release you just cut is not the release anyone else gets. Before any release you must delete the lockfile, re-resolve with `dart pub get`, and then set every caret constraint to the version the resolver actually picked.

Sources: [AGENTS.md](AGENTS.md#L239-L252)

This repository is a live illustration of why the rule exists. The `pubspec.yaml` declares `zuraffa: ^7.6.1`, but the committed lockfile resolves `zuraffa` to **7.6.0** — a developer who clones today and runs `dart pub get` receives 7.6.0, not the 7.6.1 release the manifest advertises. That is exactly the "stale lockfile" failure the rule names, and the fix is the lockfile dance above, not a bigger version number.

Sources: [pubspec.yaml](pubspec.yaml#L19-L19), [pubspec.lock](pubspec.lock#L668-L675)

The rule has a second half that beginners often miss: after re-resolving, run `dart pub outdated` and look at what is still held back — packages whose declared constraint refuses an available upgrade. The publish **continues as normal** (you do not block the release), but you **must file a GitHub chore issue** listing the package names, current and available versions, and whether a constraint or a transitive pin is holding each one. A publish that silently leaves upgrades on the table is not a smaller publish; it is a publish nobody knows is stale. Two corollaries: a `dart pub upgrade` that changes nothing is a signal to widen a constraint, and transitive holds are still chore material even though they are not this repo's constraint to widen.

Sources: [AGENTS.md](AGENTS.md#L254-L278)

## CHANGELOG Conventions: Two Eras in One File

The `CHANGELOG.md` has an unusual but deliberate shape: it contains **two eras** stacked in one file. Fleet releases (7.6.1 down to 7.2.0) are prepended at the very top, *above* the original `# Changelog` heading; below that heading sits the standalone era (0.1.1 and 0.1.0) from before the fleet policy existed, when this repository was split out of the core monorepo with its git history preserved. Newest entries always go at the top of the fleet era.

Sources: [CHANGELOG.md](CHANGELOG.md#L1-L62)

| Era | Versions present | Position in file | Character of entries |
|---|---|---|---|
| Fleet (mono-version) | 7.6.1 → 7.2.0 | Above the `# Changelog` heading | One dense paragraph per release, fleet-wide scope |
| Standalone | 0.1.1, 0.1.0 | Below the `# Changelog` heading | Split-from-monorepo history, local concerns |

Sources: [CHANGELOG.md](CHANGELOG.md#L1-L62)

The entry format is `## <version> - <YYYY-MM-DD>` followed by a single dense paragraph that names the fleet-wide changes and the issue numbers they close. The 7.6.1 entry, for example, records the pub.dev **pana score** improvements (pana is the pub.dev quality scorer) — an `example/README.md` added to twelve packages and all analyzer infos cleared — which is why this repository carries an `example/README.md` at all. The 7.4.2 entry records the adoption of the `graphql_plus` fork, a decision detailed in [Query Timeout Hardening and the graphql_plus Fork](9-query-timeout-hardening-and-the-graphql_plus-fork).

Sources: [CHANGELOG.md](CHANGELOG.md#L1-L17), [example/README.md](example/README.md#L1-L5)

## Version and Tag History

The repository's released versions fall into the two eras described above. Note the tag pattern: git tags exist **only** for the standalone 0.1.x era (`v0.1.0`, `v0.1.1`); the 7.x fleet releases are coordinated from the core repository through `update_fleet.sh` and are not tagged here.

| Version | Date | What it was |
|---|---|---|
| 0.1.0 | standalone era | Initial split from the zuraffa monorepo, history preserved |
| 0.1.1 | standalone era | Dropped the local-sibling override; `test` bumped to `^1.33.0` |
| 7.2.0 → 7.3.6 | 2026-10-28 → 2026-11-02 | Mono-version fleet alignment begins |
| 7.4.1 → 7.4.2 | 2026-11-11 → 2026-11-12 | Fleet alignment; `graphql_plus` ^5.2.6 adopted |
| 7.5.0 | 2026-11-15 | Fleet alignment; signal lifecycle fixes |
| 7.6.0 | 2026-11-19 | Fleet alignment; `graphql_plus` raised to ^5.3.0 |
| 7.6.1 | 2026-11-20 | Fleet alignment; pana score improvements |

Sources: [CHANGELOG.md](CHANGELOG.md#L1-L62), [pubspec.yaml](pubspec.yaml#L15-L19)

## Quality Gates and Merge Governance

A release is only as good as the gate in front of it, and in this fleet the gate is run **locally**. GitHub Actions is billing-blocked on the private repos — every workflow run ends in about three seconds with zero steps executed — so a red check in the pull-request page is noise, not signal. The real answer comes from `./scripts/local_ci.sh`, which parses `.github/workflows/*` at run time and executes the matching jobs and steps in order; edit the workflow and the local run changes with it, so there is no second copy to drift. The full mechanics are covered in [Local CI Execution and SpecKit Agent Workflows](21-local-ci-execution-and-speckit-agent-workflows).

Sources: [scripts/local_ci.sh](scripts/local_ci.sh#L1-L24), [AGENTS.md](AGENTS.md#L153-L173), [.github/workflows/ci.yml](.github/workflows/ci.yml#L1-L6)

Finally, no release merges itself. Every pull request in these repos is owned by the **forklift pool**, which mints three tasks in order — `PR review`, `Apply review fixes`, and `Merge PR` — and that chain is the only sanctioned path from "PR opened" to "PR merged". Never merge or close a pull request by hand, even one that looks finished: a hand merge lands the code while review findings are still open, and the pool's fixes task is then killed by its closed-PR guard, dropping every finding with nobody to own it. The release work described on this page reaches pub.dev only after the pool's `Merge PR` row reads `done`.

Sources: [AGENTS.md](AGENTS.md#L39-L81)

## Troubleshooting

| Symptom | Likely cause | What to check |
|---|---|---|
| `dart pub get` resolves `zuraffa` 7.6.0 while `pubspec.yaml` says `^7.6.1` | Stale lockfile — the lockfile is what ships | Run the lockfile dance: `rm -f pubspec.lock && dart pub get`, then align constraints |
| Release left upgrades on the table | `pub outdated` holds never filed | File a chore issue with package names, current/available versions, and the holding constraint |
| README install snippet shows an old version | Incomplete bump | The bump must refresh README to the release version in the same change |
| `dart pub publish --dry-run` errors | Package shape problem (files, metadata, changelog) | Fix before step 6; the dry-run must report no errors |
| Red CI check on the PR page | Actions billing-blocked — runs end in ~3s with no steps | Run `./scripts/local_ci.sh` for the real signal |
| You are tempted to merge the release PR yourself | Hand merges break the review chain | Wait for the pool's `Merge PR` row to read `done` |

Sources: [AGENTS.md](AGENTS.md#L239-L278), [PUBLISH.md](PUBLISH.md#L12-L25), [scripts/local_ci.sh](scripts/local_ci.sh#L1-L12)

## Next Steps

With the release rules understood, continue in this order:

1. **[Local CI Execution and SpecKit Agent Workflows](21-local-ci-execution-and-speckit-agent-workflows)** — run the exact gate a release must pass, locally.
2. **[Enabling the GraphQL Capability and Sibling Core Setup](3-enabling-the-graphql-capability-and-sibling-core-setup)** — see how the version constraints on `zuraffa` shape day-to-day development.
3. **[Query Timeout Hardening and the graphql_plus Fork](9-query-timeout-hardening-and-the-graphql_plus-fork)** — the fork dependency whose version bumps appear throughout the fleet changelog.
4. **[CLI Commands and the Standalone Executable Entrypoint](19-cli-commands-and-the-standalone-executable-entrypoint)** — the tooling surface that ships inside each published release.