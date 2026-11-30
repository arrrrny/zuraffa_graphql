This page documents how `zuraffa_graphql` exposes its schema-to-code generation capability through the command line: the `GraphqlGenerateCommand` argument surface, the two distinct invocation paths (an embedded `zfa graphql` group versus a standalone `zuraffa_graphql` executable), the runtime flow from schema resolution to file emission, and the error/exit semantics that govern the process. It deliberately stops at the CLI boundary — the generation internals live in the pipeline and orchestrator pages, and the client/DI surfaces are covered elsewhere.

Sources: [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L24-L58), [zuraffa_graphql.dart](bin/zuraffa_graphql.dart#L1-L17)

## Two Command Surfaces, One Engine

The package exposes the same generation engine through **two complementary entry surfaces** that both converge on a single `GraphqlGenerateCommand`. The first is an **embedded command group**: `GraphqlCommand` (named `graphql`) wraps `GraphqlGenerateCommand` as its `generate` subcommand, so when the GraphQL capability is enabled inside a host Zuraffa project the core `zfa` CLI can route `zfa graphql generate ...` to it. The second is a **standalone executable**: `bin/zuraffa_graphql.dart` builds its own `CommandRunner` and registers `GraphqlGenerateCommand` directly, yielding the invocation shape `zuraffa_graphql generate --schema=... --output=...`. Both paths execute identical logic because they share the same command class.

```mermaid
flowchart TD
    A["zfa CLI<br/>(host project)"] -->|"graphql capability enabled"| B["GraphqlCommand<br/>name: graphql"]
    B --> C["GraphqlGenerateCommand<br/>name: generate"]
    D["dart run / pub global activate"] -->|"bin/zuraffa_graphql.dart"| E["CommandRunner<br/>name: zuraffa_graphql"]
    E --> C
    C --> F["SliceOrchestrator.generateAll()"]
```

The distinction matters for invocation: the embedded path nests under the `graphql` group (`zfa graphql generate`), while the standalone runner attaches `generate` at the top level (`zuraffa_graphql generate`). The table below summarizes the two surfaces and where each is wired.

| Aspect | Embedded group (`GraphqlCommand`) | Standalone (`bin/zuraffa_graphql.dart`) |
| --- | --- | --- |
| Command name | `graphql` (group) → `generate` (subcommand) | `zuraffa_graphql` (runner) → `generate` |
| Registration | `addSubcommand(GraphqlGenerateCommand())` | `..addCommand(GraphqlGenerateCommand())` |
| Host | Core `zfa` CLI via the `ZfaExecutable` no-JIT seam | Dart's `bin/` executable convention |
| Example invocation | `zfa graphql generate --schema=...` | `zuraffa_graphql generate --schema=...` |

Sources: [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L9-L36), [zuraffa_graphql.dart](bin/zuraffa_graphql.dart#L4-L16)

## The Standalone Executable Entrypoint

The file `bin/zuraffa_graphql.dart` is the package's executable entrypoint. Its `main` function constructs a `CommandRunner<void>` named `zuraffa_graphql` with the description *"Zuraffa GraphQL capability commands"* and registers a single command — `GraphqlGenerateCommand` — before delegating to `runner.run(args)`. Because Dart automatically exposes each top-level `.dart` file under `bin/` as an executable named after the file (there is no explicit `executables:` block in `pubspec.yaml`), this file becomes runnable as `zuraffa_graphql` after activation or via `dart run`.

The entrypoint's own documentation frames its role precisely: it is the companion target that the core `zfa graphql generate` command **delegates to through the `ZfaExecutable` no-JIT seam** when the GraphQL capability is enabled and this package is resolvable in the target project. The invocation shape is forwarded verbatim, which is why the standalone runner and the embedded group can share one command class without divergence. This design is the direct consequence of the *trim-heavy-deps* split (spec 1653, issue #1661) that moved the GraphQL stack out of core into this optional companion package.

Sources: [zuraffa_graphql.dart](bin/zuraffa_graphql.dart#L4-L17), [pubspec.yaml](pubspec.yaml#L1-L33)

## The `generate` Command and Its Argument Surface

`GraphqlGenerateCommand` (name `generate`, description *"Generate Dart code from GraphQL schema"*, invocation `zfa graphql generate`) defines its entire interface through a single static `ArgParser`. The parser declares three value options and two flags, with short abbreviations provided for the three most-used options. The `--output` option carries a default of `lib/graphql`, and `--verbose` is explicitly non-negatable so that only its enabling form is accepted.

| Flag / Option | Abbr. | Type | Default | Purpose |
| --- | --- | --- | --- | --- |
| `--schema` | `-s` | option | — | Path to `schema.json` |
| `--output` | `-o` | option | `lib/graphql` | Output directory |
| `--endpoint` | `-e` | option | — | GraphQL endpoint URL |
| `--force` | `-f` | flag | `false` | Force refresh schema from endpoint |
| `--verbose` | — | flag (non-negatable) | `false` | Print full error stack traces |

Sources: [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L31-L58)

## Execution Flow: Schema Resolution to Code Generation

The command's `run()` method reads the parsed arguments, then resolves a `GraphQLSchema` through a **three-way branch**. If `--schema` is supplied, the file is read and parsed via `SchemaParser.parse(jsonDecode(...))`; if `--endpoint` is supplied instead, a `SchemaCache` rooted at `.zfa_cache` loads (and optionally force-refreshes) the schema; if neither is present, the command emits an error and exits through the controlled `_CommandExit` path. Once a schema is in hand, a `SliceOrchestrator` is constructed with the schema, output directory, and force flag, and `generateAll()` performs the actual emission. Progress and the resulting file list are printed to `stdout` with a lightweight emoji-prefixed format.

```mermaid
flowchart TD
    S(["run() start"]) --> Q{"--schema provided?"}
    Q -->|"yes"| RF["File(schemaPath)"]
    RF --> RE{"file exists?"}
    RE -->|"no"| E1["_CommandExit<br/>Schema file not found"]
    RE -->|"yes"| SP["SchemaParser.parse(jsonDecode)"]
    Q -->|"no"| EP{"--endpoint provided?"}
    EP -->|"yes"| SC["SchemaCache('.zfa_cache').load<br/>(forceRefresh = --force)"]
    EP -->|"no"| E2["_CommandExit<br/>Provide --schema or --endpoint"]
    SP --> ORCH["SliceOrchestrator(schema, outputDir, force)"]
    SC --> ORCH
    ORCH --> GA["generateAll()"]
    GA --> OUT["print generated file list"]
```

Note that `--force` is threaded into two places: it is passed to the `SchemaCache.load` call as `forceRefresh` (to bypass the endpoint cache) and separately to the `SliceOrchestrator` as `force` (to overwrite existing output files). The orchestrator's file-writing and preservation behavior is documented in the preservation and pipeline pages rather than here.

Sources: [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L60-L106), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L15-L48)

## Error Handling and Exit Semantics

The command uses a small internal signal type, `_CommandExit`, to distinguish **anticipated, user-facing failures** (missing schema file, missing `--schema`/`--endpoint`) from unexpected ones. A caught `_CommandExit` is re-thrown as a `UsageException` carrying the command's `usage` string, which the `args` runner renders as a structured usage error. Any other exception is written to `stderr` as `❌ Error: ...`, the process `exitCode` is set to `1`, and the error is re-thrown; when `--verbose` is active, the full stack trace is additionally printed to `stderr`. This split keeps expected misconfigurations terse and actionable while preserving full diagnostics behind an opt-in flag.

| Failure class | Trigger | Handling | Exit effect |
| --- | --- | --- | --- |
| `_CommandExit` | Missing schema file / no `--schema` or `--endpoint` | Re-thrown as `UsageException(message, usage)` | Usage error via `args` runner |
| Unexpected error | Any other throwable during load/generate | `stderr` message, optional stack trace, re-throw | `exitCode = 1` |
| Success | Generation completes | Prints file count and list to `stdout` | `exitCode` unchanged |

Sources: [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L68-L124)

## Invocation Quick Reference

The following invocations cover the common cases. The standalone form targets the companion executable directly, while the embedded form routes through the host `zfa` CLI; both accept the same options.

```bash
# Standalone: generate from a local schema into the default output dir
zuraffa_graphql generate --schema=schema.json

# Standalone: explicit output directory + short flags
zuraffa_graphql generate -s schema.json -o lib/graphql

# Standalone: pull schema from an endpoint with a forced refresh, verbose errors
zuraffa_graphql generate --endpoint=https://api.example.com/graphql --force --verbose

# Embedded: same engine via the host zfa CLI (graphql group)
zfa graphql generate --schema=schema.json --output=lib/graphql
```

Sources: [zuraffa_graphql.dart](bin/zuraffa_graphql.dart#L11-L17), [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L28-L58)

## Where to Go Next

Having traced how the CLI parses arguments and drives generation, continue into the generation internals with [The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline) and [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods). For how existing output is protected across runs (the `--force` behavior), see [Non-Destructive Document Preservation and Unvalidated Fallbacks](17-non-destructive-document-preservation-and-unvalidated-fallbacks). To understand the surrounding quality gates and automation that exercise this command, proceed to [Golden and Regression Testing Strategies](20-golden-and-regression-testing-strategies) and [Local CI Execution and SpecKit Agent Workflows](21-local-ci-execution-and-speckit-agent-workflows).