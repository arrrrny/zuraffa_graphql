This page explains the one architectural idea that governs everything else in **zuraffa_graphql**: GraphQL is an *optional capability* that lives in a companion package rather than in the core framework, and enabling it is a deliberate, two-part act — flipping the capability on inside a Zuraffa project, and (when you develop this repository itself) wiring a sibling checkout of the core. By the end you will understand why the package exists as a split, what `zfa plugin enable graphql` actually changes, how the core `zfa` CLI reaches the code in this repository, and how the local/sibling setup is meant to be arranged.

Sources: [README.md](README.md#L14-L25), [lib/zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L1-L7), [pubspec.yaml](pubspec.yaml#L1-L19)

## Why GraphQL Is a Separate Capability

The package exists for one reason: to keep the heavyweight `graphql`/`gql` dependency stack out of applications that never talk to a GraphQL server. In zuraffa ≤6.x these APIs lived inside `package:zuraffa` itself; the split (spec `1653-trim-heavy-deps`, issue [#1661](https://github.com/arrrrny/zuraffa/issues/1661)) moved the whole GraphQL surface into this standalone companion so that **core-only consumers stay lean**. The barrel file states this contract in its own header, and the README frames the package as an *optional companion* that "carries the heavyweight `graphql`/`gql` dependency stack."

Sources: [lib/zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L1-L7), [README.md](README.md#L14-L25), [CHANGELOG.md](CHANGELOG.md#L46-L62)

The diagram below shows the dependency shape you are opting into. Read it as a set of arrows: your app depends on the lean core, *optionally* depends on this companion, and only the companion drags in the heavy network/codegen stack. The dashed arrow is the enablement signal — the core CLI writes a `graphql` block into `.zfa.json`, and this package reads it at runtime.

```mermaid
graph LR
    APP["Your Zuraffa app"] -->|depends on| CORE["zuraffa (core)<br/>lean · no graphql stack"]
    APP -->|optional| GQL["zuraffa_graphql<br/>this companion"]
    GQL -->|depends on| CORE
    GQL -->|pulls in| HEAVY["graphql_plus · gql<br/>code_builder · dart_style"]
    CORE -.->|"zfa plugin enable graphql<br/>writes .zfa.json"| CFG[".zfa.json"]
    GQL -->|reads graphql block| CFG
```

Sources: [pubspec.yaml](pubspec.yaml#L11-L19), [lib/src/client/graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L5-L45)

## The Dependency Contract

Before enabling anything, know exactly what the package pins. The companion declares a hosted `zuraffa: ^7.6.1` peer plus the GraphQL and codegen stack, and it targets a modern Dart SDK. The single `dependency_overrides` entry that remains is a fleet-wide `xml` pin, not a `zuraffa` pin — a detail that matters for the sibling setup discussed later.

| Dependency | Constraint | Role |
|---|---|---|
| `zuraffa` | `^7.6.1` | Core framework peer (DI container, signals, schema types) |
| `graphql_plus` | `^5.3.0` | Forked GraphQL client runtime (QueryManager hardening) |
| `gql` | `^1.0.1` | GraphQL AST for document building |
| `code_builder` / `dart_style` | `^4.12.0` / `^3.1.13` | Emit and format generated Dart |
| `args` / `http` / `path` | `^2.7.0` / `^1.6.0` / `^1.9.1` | CLI parsing, HTTP transport, file paths |
| `xml` (override) | `7.1.0` | Fleet-wide pin so graphs pulling abandoned `minio` resolve |
| Dart SDK | `^3.11.0` | Language/runtime floor |

Sources: [pubspec.yaml](pubspec.yaml#L8-L27)

## Enabling the Capability in a Zuraffa Project

Enabling is a three-step sequence: add the package, flip the capability on, then import the single public surface. The middle step — `zfa plugin enable graphql` — is what records the capability in your project's `.zfa.json` so the core toolchain knows to route GraphQL work to this companion.

```bash
# 1. Add the companion package
dart pub add zuraffa_graphql

# 2. Enable the capability in the Zuraffa project
zfa plugin enable graphql
```

Once enabled, a single import exposes the entire API — client, codegen, document, and validation classes — with no additional imports required.

```dart
import 'package:zuraffa_graphql/zuraffa_graphql.dart';
```

Sources: [README.md](README.md#L37-L57), [lib/zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L9-L21)

The "capability enabled" state is not a hidden flag — it is the presence of a `graphql` block in `.zfa.json`, which `GraphQLClientConfig.fromJson` reads directly. The `endpoint` is the only field the runtime treats as meaningful for wiring; `subscriptions`, `wsEndpoint`, and `headers` refine the client. (A full field-by-field treatment of endpoints and headers lives in [Configuring Client Endpoints, Headers, and Application Initialization](5-configuring-client-endpoints-headers-and-application-initialization).)

```json
{
  "graphql": {
    "endpoint": "https://api.example.com/graphql",
    "subscriptions": true,
    "wsEndpoint": "wss://api.example.com/graphql",
    "headers": { "vendure-token": "{{VENDURE_TOKEN}}" }
  }
}
```

Sources: [lib/src/client/graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L5-L45)

## How the Core CLI Reaches This Package

A subtle but important mechanism makes the capability feel native: you keep typing `zfa graphql generate`, and the core CLI transparently forwards the work into this repository's executable. The companion ships its own entrypoint, `bin/zuraffa_graphql.dart`, whose header documents the contract — the core `zfa graphql generate` command **delegates through the `ZfaExecutable` no-JIT seam when the graphql capability is enabled and this package is resolvable in the target project**, forwarding the invocation shape verbatim.

The sequence below traces that hand-off. The prerequisite to read it: `zfa` is the core CLI, the *seam* is the core's no-JIT dispatch point, and `bin/zuraffa_graphql.dart` is a thin `CommandRunner` that mounts the `generate` subcommand defined in this package.

```mermaid
sequenceDiagram
    participant Dev as Developer
    participant Zfa as zfa (core CLI)
    participant Seam as ZfaExecutable no-JIT seam
    participant Bin as zuraffa_graphql (bin)
    participant Cmd as GraphqlGenerateCommand
    Dev->>Zfa: zfa graphql generate --schema=schema.json
    Zfa->>Seam: capability enabled + package resolvable?
    Seam->>Bin: forward args verbatim
    Bin->>Cmd: run generate subcommand
    Cmd-->>Dev: prints generated file list
```

Sources: [bin/zuraffa_graphql.dart](bin/zuraffa_graphql.dart#L1-L17), [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L9-L58)

The `generate` subcommand itself accepts `--schema`/`--endpoint`, `--output` (default `lib/graphql`), `--force`, and `--verbose`, then hands a loaded `GraphQLSchema` to the `SliceOrchestrator`. The full generation walkthrough is out of scope here — see [Generating Your First Full-Stack GraphQL Slice](4-generating-your-first-full-stack-graphql-slice) and [The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline).

Sources: [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L60-L118)

## Sibling Core Setup for Local Development

There are two distinct setups, and beginners often conflate them. **Consuming** the package from pub.dev needs nothing but `dart pub add`. **Developing this repository** is where the *sibling core checkout* comes in: the README documents that a checkout of [arrrrny/zuraffa](https://github.com/arrrrny/zuraffa) at `../zuraffa` sits next to this one, so the toolchain can resolve the core during `dart pub get`, `dart analyze`, and `dart test`.

```text
~/Developer/
├── zuraffa/           # core checkout (any branch)
└── zuraffa_graphql/   # this repository
```

Sources: [README.md](README.md#L59-L76)

Here is the part that must be stated precisely, because the repository's own files have drifted. The README describes a `dependency_overrides` entry that pins `zuraffa` to `../zuraffa`, but the **current `pubspec.yaml` contains no such entry** — its only override is `xml: 7.1.0`. The history explains why: the override was added at `0.1.0`, dropped at `0.1.1` once zuraffa 7.x was published, later restored for development, and then repeatedly stripped by fleet automation (`build(fleet): strip sibling path overrides from the adapter pubspecs`) ahead of each mono-version release. `PUBLISH.md` now states the local override "has been removed for good."

| Moment | `zuraffa` override in `pubspec.yaml` | Evidence |
|---|---|---|
| `0.1.0` initial split | `path: ../zuraffa` present | [CHANGELOG.md](CHANGELOG.md#L53-L60) |
| `0.1.1` | dropped (hosted constraint resolves) | [CHANGELOG.md](CHANGELOG.md#L46-L51) |
| mid-cycle | restored for dev | git `chore: restore dev dependency_overrides` |
| fleet releases (7.2.0 → 7.6.1) | stripped before each release | git `build(fleet): strip sibling path overrides` |
| **current (7.6.1)** | **absent — only `xml: 7.1.0` remains** | [pubspec.yaml](pubspec.yaml#L24-L27), [PUBLISH.md](PUBLISH.md#L5-L10) |

Sources: [pubspec.yaml](pubspec.yaml#L24-L27), [PUBLISH.md](PUBLISH.md#L5-L10), [CHANGELOG.md](CHANGELOG.md#L46-L62)

Continuous integration reproduces the sibling layout on its own. The workflow checks the companion repo, then checks the core out into `zuraffa-core`, runs a `sed` intended to repoint a `path: ../zuraffa` override at that folder, and finally runs `dart pub get`, `dart format`, `dart analyze`, and `dart test`. Because the current `pubspec.yaml` has no `path: ../zuraffa` line, that `sed` is a no-op today and CI resolves the hosted `zuraffa: ^7.6.1` — the sibling checkout is staged but not actually wired in. Treat the sibling layout as the documented development convention; verify the override line before relying on it.

Sources: [.github/workflows/ci.yml](.github/workflows/ci.yml#L8-L39)

Because GitHub Actions is billing-blocked on the private repos (runs end in ~3s with zero steps), the same gate is meant to be run locally with `./scripts/local_ci.sh`, which parses `.github/workflows/*` at run time and executes the matching jobs and steps in order rather than keeping a second copy.

Sources: [scripts/local_ci.sh](scripts/local_ci.sh#L1-L24), [AGENTS.md](AGENTS.md#L153-L173)

## Versioning and Publishing Constraints

One fleet rule constrains every change you make here: **all zuraffa packages share a single version number**. When you bump the version you must bump the whole fleet with `../zuraffa/scripts/update_fleet.sh <version>`, and the install guide in this repo's README must be updated to that same release version in the same change. The publish path itself is a fixed six-step sequence with no override to remove beforehand, because the local `zuraffa` override no longer exists.

Sources: [PUBLISH.md](PUBLISH.md#L12-L25)

## Troubleshooting

| Symptom | Likely cause | What to check |
|---|---|---|
| `zfa graphql generate` does nothing / unknown command | Capability not enabled, or companion not resolvable | Run `zfa plugin enable graphql`; confirm `zuraffa_graphql` is a dependency |
| `dart pub get` fails resolving `zuraffa` locally | No sibling checkout and no override present | Add `../zuraffa` sibling, or rely on hosted `^7.6.1` per [PUBLISH.md](PUBLISH.md#L5-L10) |
| `GraphQLClientProvider not initialized` at runtime | `initialize()` not called before `.client` | Initialize the provider during startup (see [Configuring Client Endpoints, Headers, and Application Initialization](5-configuring-client-endpoints-headers-and-application-initialization)) |
| Local CI red but GitHub green check is meaningless | Actions billing-blocked | Run `./scripts/local_ci.sh` for the real signal |

Sources: [bin/zuraffa_graphql.dart](bin/zuraffa_graphql.dart#L4-L16), [lib/src/client/graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L14-L48), [scripts/local_ci.sh](scripts/local_ci.sh#L1-L12)

## Next Steps

With the capability enabled and the core setup understood, continue in order:

1. **[Generating Your First Full-Stack GraphQL Slice](4-generating-your-first-full-stack-graphql-slice)** — run the delegated `generate` command end to end.
2. **[Configuring Client Endpoints, Headers, and Application Initialization](5-configuring-client-endpoints-headers-and-application-initialization)** — turn the `.zfa.json` block into a live client.
3. **[CLI Commands and the Standalone Executable Entrypoint](19-cli-commands-and-the-standalone-executable-entrypoint)** — go deeper on the `ZfaExecutable` seam and `CommandRunner`.
4. **[Local CI Execution and SpecKit Agent Workflows](21-local-ci-execution-and-speckit-agent-workflows)** and **[Fleet Mono-Versioning and Publishing Conventions](22-fleet-mono-versioning-and-publishing-conventions)** — master the quality gates and release rules.