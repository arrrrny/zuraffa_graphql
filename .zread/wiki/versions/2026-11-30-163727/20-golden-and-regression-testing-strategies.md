Testing in `zuraffa_graphql` is not a single uniform suite but a **three-tier defense** engineered around one hard reality: this package is a *code generator*, so its most dangerous failure mode is not a thrown exception but a silently wrong artifact — an entity with the wrong nullability, a union that fails to dispatch, a datasource that imports stock `graphql` instead of the `graphql_plus` fork. The suite answers that threat with **golden tests** that pin the exact shape of generated output, **regression tests** that guard a single documented production incident, and **unit tests** that lock pure logic. All 49 test cases across 10 files run under one CI gate that is deliberately mirrored locally because GitHub Actions is billing-blocked on the private fleet. This page explains how those tiers fit together, why each exists, and how to read a failure.

Sources: [pubspec.yaml](pubspec.yaml#L21-L22), [ci.yml](.github/workflows/ci.yml#L32-L39)

## The Three-Tier Test Taxonomy

The suite partitions by *what kind of truth* each test protects, not by which file it lives in. Golden tests assert **generated-text invariants** — they run a generator and check that the emitted Dart source contains the substrings that constitute a correct artifact. Regression tests assert **a specific historical failure never recurs**. Unit tests assert **pure-function contracts** with no I/O. The distinction matters because a golden failure tells you the *generator's output drifted*, a regression failure tells you *a fixed bug came back*, and a unit failure tells you *a helper's logic broke* — three different remediation paths.

| Tier | Files | Cases | Asserts On | Failure Means |
|------|-------|-------|------------|---------------|
| **Golden** | `golden_test`, `track_3_3/3_4/3_5_golden_test` | 14 | Generated source substrings | Generator output shape drifted |
| **Regression** | `query_timeout_regression_test` | 2 | Runtime behavior of a fixed incident | A patched production bug returned |
| **Unit** | `graphql_client`, `graphql_document_builder`, `graphql_validator`, `gql_file_preserver`, `naming_utils` | 33 | Pure logic / config parsing | A helper or parser contract broke |

Sources: [golden_test.dart](test/golden_test.dart#L8-L166), [query_timeout_regression_test.dart](test/query_timeout_regression_test.dart#L17-L93), [naming_utils_test.dart](test/naming_utils_test.dart#L5-L67)

## Golden Testing: The Generation Contract

Every golden test follows the same **arrange-act-assert rhythm**: build a `GraphQLSchema` in memory, drive a generator (`SliceOrchestrator`, `DatasourceGenerator`, `UnionGenerator`, `DiGenerator`, or `GraphQLDocumentBuilder`), then assert that the produced source contains the substrings that define correctness. There is no checked-in `.golden` fixture file — the "golden" is the *set of substring assertions* themselves, which makes the contract explicit and reviewable in the test body rather than hidden in a snapshot that no one reads.

The canonical example generates a full slice into a temporary directory and asserts the presence of entities, DTOs, sealed unions, and DI wiring, then tears the directory down. The `setUp`/`tearDown` pair creates and recursively deletes a `Directory.systemTemp` sandbox, so golden tests never touch the working tree and never leak artifacts between runs.

```mermaid
flowchart TD
    A["Build GraphQLSchema in memory"] --> B["Drive generator<br/>(Orchestrator / Datasource / Union / DI)"]
    B --> C["Emit Dart source<br/>to tempDir or string"]
    C --> D{"Assert substrings<br/>.contains(...)"}
    D -->|all present| E["PASS: contract held"]
    D -->|any missing| F["FAIL: output drifted"]
    C -.-> G["tearDown deletes tempDir"]
```

Sources: [golden_test.dart](test/golden_test.dart#L11-L14), [golden_test.dart](test/golden_test.dart#L93-L131)

The full-stack golden test is the highest-value case because it exercises the entire pipeline at once: it confirms `class $Product` with `fromJson`/`toJson`, `class $ProductListOptions`, a `sealed` union carrying `__typename`, and a `configureGraphqlDi` function referencing `ZuraffaContainer`. A second case in the same file isolates **nullability**, asserting `final String id` for a non-null field and `final String? description` for a nullable one — the single most common codegen defect, pinned in isolation so a nullability regression is unambiguous.

Sources: [golden_test.dart](test/golden_test.dart#L99-L131), [golden_test.dart](test/golden_test.dart#L133-L165)

## Track-Scoped Golden Suites

The three `track_3_*` files map golden coverage onto the feature tracks that produced each capability, keeping the test suite legible against the project's own history. Each track file is a `group` named for its capability, and each `test` inside pins one behavior of that track.

| Track | Capability Under Test | Key Invariants Asserted |
|-------|----------------------|-------------------------|
| **3.3** | Subscription & watch methods | `watchProductUpdated` + `subscribeTo` when enabled; stub with "subscriptions disabled" when off; `graphql_plus` import in datasource and DI |
| **3.4** | Union-to-sealed mapping & errors | `sealed class $$AddItemToOrderResult`, entity-reuse imports, `__typename` switch, `_errorConfig`/`_mapError`, wildcard `*Error` category |
| **3.5** | gql plugin & document tooling | `.graphql` generate→validate→preserve→force lifecycle, `documents.dart` with `DocumentNode`, datasource uses `productDocument`, `# UNVALIDATED` fallback |

Sources: [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L6-L110), [track_3_4_golden_test.dart](test/track_3_4_golden_test.dart#L6-L231), [track_3_5_golden_test.dart](test/track_3_5_golden_test.dart#L7-L150)

Track 3.3 is notable for asserting the **fork boundary** explicitly: both the datasource and the DI module must emit `import 'package:graphql_plus/graphql_plus.dart'`, never stock `graphql`. This is a golden test guarding a *dependency* decision, not just a text shape — if a future refactor reintroduces the stock import, the golden fails before the timeout regression ever gets a chance to fire in production. Track 3.4's most subtle case verifies that a datasource generated *without* an `ErrorMappingConfig` omits the `_errorConfig` and `_mapError` machinery entirely while still unwrapping the union — proving the generator is conditional, not just additive.

Sources: [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L42-L47), [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L84-L88), [track_3_4_golden_test.dart](test/track_3_4_golden_test.dart#L186-L215)

Track 3.5 is the only golden suite that performs real **filesystem I/O**, walking the preserver's full decision lifecycle: `generate` a new file, `preserve` a valid user edit, `overwrite` on `--force`, and emit a `documents.dart` that compiles `.graphql` files into `DocumentNode` constants. It closes by asserting the unvalidated fallback stamps `# UNVALIDATED` and `no schema cache available` into the serialized text — the visible marker that the preserver later uses to reclaim unvalidated files.

Sources: [track_3_5_golden_test.dart](test/track_3_5_golden_test.dart#L13-L58), [track_3_5_golden_test.dart](test/track_3_5_golden_test.dart#L135-L149)

## Regression Testing: The Timeout Guard

The single regression file is the clearest expression of the project's testing philosophy: it exists to guard **one documented production incident** — the `QueryManager` double-completion crash (zuraffa_vendure #4/#8) that the `graphql_plus` fork was created to fix. The test's own doc comment is a bug report: stock `graphql` 5.2.4 completed the completer from `onData` unguarded, so a response arriving *after* `Stream.timeout` had already settled the query threw `Bad state: Future already completed` from inside an async callback and took the app down.

The regression test reproduces the exact race with a controllable `Link.function` that delays its response. It sets a 200ms response delay against a 20ms `queryRequestTimeout`, then asserts two things: the query reports a `TimeoutException`, and — critically — a 400ms wait after the timeout produces **no crash**, because the fork swallows the late response instead of completing the settled future. A second test proves the client stays *usable* after a timeout: a fresh fast client answers a follow-up query with real data.

```mermaid
sequenceDiagram
    participant T as Test
    participant C as GraphQLClient (graphql_plus)
    participant L as Delayed Link
    T->>C: query(timeout=20ms)
    C->>L: request
    Note over C: 20ms elapses → TimeoutException
    L-->>C: response @200ms (LATE)
    Note over C: fork guards completer → no-op<br/>(no "Future already completed")
    T->>C: query(fast client)
    C-->>T: data {product: {...}} ✓
```

Sources: [query_timeout_regression_test.dart](test/query_timeout_regression_test.dart#L6-L16), [query_timeout_regression_test.dart](test/query_timeout_regression_test.dart#L44-L91)

This test is deliberately behavioral rather than golden: it does not inspect generated text, it drives the real `GraphQLClient` from `graphql_plus` and observes runtime behavior. That is the correct choice for a concurrency bug — the defect was a *timing* interaction, and only a timing-aware test can catch its return. For the full background on why the fork exists and how the timeout is wired, see [Query Timeout Hardening and the graphql_plus Fork](9-query-timeout-hardening-and-the-graphql-plus-fork).

Sources: [query_timeout_regression_test.dart](test/query_timeout_regression_test.dart#L21-L42), [pubspec.yaml](pubspec.yaml#L15-L15)

## Unit Tests: Locking Pure Contracts

The five unit files cover the deterministic, side-effect-free surface of the package, and they are the cheapest tests to run and reason about. `naming_utils_test` is the largest with 12 cases, exhaustively pinning `NamingUtils.documentVarName` across snake_case, PascalCase, kebab-case, spaces, `.graphql` extensions, empty strings, and separator-only inputs — plus a **collision-safety** property that maps a set of distinct names and asserts the outputs stay distinct, which is the invariant that protects document-variable de-duplication downstream.

| Unit File | Contract Locked | Notable Cases |
|-----------|-----------------|---------------|
| `naming_utils_test` | `documentVarName` normalization | 12 cases incl. collision-safety property |
| `graphql_client_test` | `GraphQLClientConfig` parsing + provider lifecycle | lazy singleton identity, dispose-rebuild |
| `graphql_document_builder_test` | AST construction & serialization | query/mutation/subscription/fragment |
| `graphql_validator_test` | Schema validation | unknown field, unknown operation field |
| `gql_file_preserver_test` | Preserver decision matrix | generate/preserve/overwrite/force/UNVALIDATED |

Sources: [naming_utils_test.dart](test/naming_utils_test.dart#L42-L52), [graphql_client_test.dart](test/graphql_client_test.dart#L58-L83), [gql_file_preserver_test.dart](test/gql_file_preserver_test.dart#L20-L67)

The `graphql_client_test` provider cases are worth calling out because they verify **lazy lifecycle semantics** — that two accesses to `.client` return the identical instance, and that `dispose()` followed by re-`initialize()` with a different endpoint produces a *different* client. These are the guarantees the DI provider surface documented in [Lazy Client Lifecycle and Dependency Injection Provider](7-lazy-client-lifecycle-and-dependency-injection-provider) depends on.

Sources: [graphql_client_test.dart](test/graphql_client_test.dart#L40-L84), [graphql_document_builder_test.dart](test/graphql_document_builder_test.dart#L50-L135)

## Mutation Testing and TDD Verification

Golden and unit tests prove *presence* of correct output, but presence is not strength — a test that asserts only `code.contains('class')` would pass on almost any generator. The project closes that gap with **mutation testing** through the `speckit-tdd-verify` skill, which delegates to `zfa tdd verify` to inject mutants and confirm the suite *kills* them. The gate verdicts are explicit: `passed` (mutants killed, discipline proven), `preflight_red` (suite is red, audit refuses to run), and `mutation survived` (a test is too weak, emit a remediation task per surviving mutant).

| Verdict | Meaning | Operator Action |
|---------|---------|-----------------|
| `passed` (exit 0) | All mutants killed | Discipline proven; report counts |
| `preflight_red` | Suite already failing | Return to `/speckit.tdd.run` |
| `mutation survived` (exit 1) | A test is weak | Strengthen the named test; re-run |
| exit 2 / 3 | Grammar or contract drift | Report verbatim; fix spec/template |

Sources: [speckit-tdd-verify/SKILL.md](.kimi-code/skills/speckit-tdd-verify/SKILL.md#L43-L66), [speckit-tdd-verify/SKILL.md](.kimi-code/skills/speckit-tdd-verify/SKILL.md#L68-L74)

The red-green-refactor loop itself is driven by `speckit-tdd-run`, which dispatches to `zfa tdd run` and treats each behavior as a cycle with recorded evidence in `tdd/cycle-log.md`. The LLM's role is deliberately narrowed to handling *honest stops* — compile errors in generated tests, generation failures, or a suite that went red mid-refactor — and it must **re-dispatch** after any fix rather than continuing by hand past a gate. This is the mechanism that keeps the golden assertions honest: a mutant that survives is a signal that a `.contains(...)` check was too loose.

Sources: [speckit-tdd-run/SKILL.md](.kimi-code/skills/speckit-tdd-run/SKILL.md#L42-L83), [speckit-tdd-run/SKILL.md](.kimi-code/skills/speckit-tdd-run/SKILL.md#L91-L100)

## The CI Gate and Its Local Mirror

The authoritative gate is `.github/workflows/ci.yml`, a single `dart` job that runs on every push to `master` and every pull request. It checks out the companion `zuraffa` core into a sibling path, rewrites the `pubspec.yaml` override to point at that checkout, then executes four ordered steps: **resolve → format → analyze → test**. The ordering is the contract — formatting and analysis fail fast before the 49 tests run, so a broken format never wastes a full test cycle.

| Step | Command | Purpose |
|------|---------|---------|
| Resolve | `dart pub get` | Fetch dependencies against CI core |
| Format | `dart format --set-exit-if-changed lib test` | Reject unformatted source |
| Analyze | `dart analyze lib test` | Static analysis gate |
| Test | `dart test` | Run all 49 cases |

Sources: [ci.yml](.github/workflows/ci.yml#L3-L6), [ci.yml](.github/workflows/ci.yml#L29-L39)

Because GitHub Actions is billing-blocked on the private fleet — every run ends in ~3s with zero steps executed, making a red check meaningless noise — `scripts/local_ci.sh` runs the *same* gate locally. Its defining design choice is that it does **not** duplicate the workflow: it parses `.github/workflows/*` at run time, selects the workflow matching the simulated event (default `pull_request`), and executes its jobs and steps in order. Edit the workflow and the local run changes with it; there is no second copy to drift. The script is candid about what it cannot reproduce — Linux vs. macOS, GitHub context expressions, `uses:` actions — and **skips those steps with a printed reason** rather than guessing, so a local green is a trustworthy answer to "is CI green?".

Sources: [local_ci.sh](scripts/local_ci.sh#L1-L12), [local_ci.sh](scripts/local_ci.sh#L26-L57), [AGENTS.md](AGENTS.md#L153-L173)

## Test Inventory and Reading a Failure

The complete suite is 49 cases across 10 files. When a run fails, the *file* tells you which remediation path to take: a golden failure means inspect the generator's emitted text against the changed schema mapping; a regression failure means the timeout race returned and the fork's guard regressed; a unit failure means a pure helper's contract broke.

| File | Cases | Tier |
|------|------:|------|
| `naming_utils_test.dart` | 12 | Unit |
| `graphql_client_test.dart` | 7 | Unit |
| `graphql_document_builder_test.dart` | 6 | Unit |
| `gql_file_preserver_test.dart` | 5 | Unit |
| `track_3_3_golden_test.dart` | 4 | Golden |
| `track_3_4_golden_test.dart` | 4 | Golden |
| `track_3_5_golden_test.dart` | 4 | Golden |
| `graphql_validator_test.dart` | 3 | Unit |
| `golden_test.dart` | 2 | Golden |
| `query_timeout_regression_test.dart` | 2 | Regression |

Sources: [golden_test.dart](test/golden_test.dart#L7-L8), [track_3_4_golden_test.dart](test/track_3_4_golden_test.dart#L6-L6), [query_timeout_regression_test.dart](test/query_timeout_regression_test.dart#L17-L18)

## Where to Go Next

Having understood how correctness is pinned, continue into the operational layer with [Local CI Execution and SpecKit Agent Workflows](21-local-ci-execution-and-speckit-agent-workflows) to see how `local_ci.sh` and the `speckit-*` skills drive the gate day to day. To understand the incident the regression test guards, read [Query Timeout Hardening and the graphql_plus Fork](9-query-timeout-hardening-and-the-graphql-plus-fork); to see the generation contracts the golden tests protect in full, read [The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline) and [Sealed Union Mapping and Structured Error Dispatch](12-sealed-union-mapping-and-structured-error-dispatch).