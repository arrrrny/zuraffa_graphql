The **full-stack slice generation pipeline** is the orchestration layer that converts a single parsed GraphQL schema into a coherent set of typed Dart artifacts — entities, DTOs, sealed unions, and dependency-injection wiring — under one output directory. This page explains the pipeline's contract, its entry points, the exact sequence it executes, the on-disk layout it produces, and the precise boundary where its responsibility ends and the document/datasource generators take over. It is the architectural spine that the more specialized pages (datasource methods, union mapping, DI registration, document tooling) hang from.

Sources: [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L6-L48), [zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L9-L20)

## From Schema to Slice: The Orchestration Contract

At first principles, a "slice" is a vertical cross-section of the application: the data shapes (entities and inputs), the polymorphic result types (unions), and the wiring that lets the rest of the app resolve those types at runtime. The pipeline's job is to take one `GraphQLSchema` value and fan it out into all of those artifacts deterministically. The central type is `SliceOrchestrator`, constructed with three inputs — the `schema`, an `outputDir`, and an optional `TypeMapper` (defaulting to `TypeMapper()`) — plus a `force` flag that governs overwrite behavior. Its single public operation, `generateAll()`, runs the whole sequence synchronously and records every path it wrote in an unmodifiable `generatedFiles` list, which the CLI later echoes back to the developer.

The diagram below shows the top-level flow from invocation to emitted files. Each node is a discrete generator the orchestrator composes; the orchestrator itself owns no generation logic beyond sequencing, directory joining, and file writing.

```mermaid
flowchart TD
    A["zuraffa_graphql generate<br/>(bin entrypoint)"] --> B["GraphqlGenerateCommand.run()"]
    B --> C{"--schema or --endpoint?"}
    C -->|schema file| D["SchemaParser.parse(json)"]
    C -->|endpoint| E["SchemaCache.load(forceRefresh)"]
    D --> F["SliceOrchestrator.generateAll()"]
    E --> F
    F --> G["_generateEntities()<br/>EntityGenerator"]
    G --> H["_generateDtos()<br/>DtoGenerator"]
    H --> I["_generateUnions()<br/>UnionGenerator"]
    I --> J["_generateDiRegistrations()<br/>DiGenerator"]
    J --> K["generatedFiles[]<br/>echoed to stdout"]
```

Sources: [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L60-L106), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L15-L48)

## Entry Points and Schema Resolution

The pipeline is reachable two ways that converge on the same command object. The standalone executable `bin/zuraffa_graphql.dart` builds a `CommandRunner` and registers `GraphqlGenerateCommand` directly, so `zuraffa_graphql generate --schema=... --output=...` works in isolation. In a full Zuraffa project, the core `zfa graphql generate` command delegates here through the `ZfaExecutable` no-JIT seam whenever the GraphQL capability is enabled and this package is resolvable — the invocation shape is forwarded verbatim. Either way, `GraphqlGenerateCommand.run()` is the front door.

Before any generation happens, the command must resolve a schema from exactly one of two sources. If `--schema` is supplied, the file is read and parsed with `SchemaParser.parse(jsonDecode(...))`; a missing file raises a controlled `_CommandExit` that surfaces as a `UsageException`. If instead `--endpoint` is supplied, a `SchemaCache` rooted at `.zfa_cache` loads (and optionally force-refreshes) the schema. Providing neither is a usage error. The `--force` flag is dual-purpose: it forces a schema refresh from the endpoint *and* is passed through to the orchestrator as its overwrite switch.

| Flag | Abbr | Default | Role in the pipeline |
|------|------|---------|----------------------|
| `--schema` | `-s` | none | Path to a `schema.json`; parsed via `SchemaParser` |
| `--output` | `-o` | `lib/graphql` | Root directory for the generated slice |
| `--endpoint` | `-e` | none | GraphQL endpoint; loaded through `SchemaCache` |
| `--force` | `-f` | `false` | Refresh schema from endpoint **and** overwrite existing files |
| `--verbose` | — | `false` | Print full stack traces on failure |

Sources: [bin/zuraffa_graphql.dart](bin/zuraffa_graphql.dart#L4-L17), [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L24-L98)

## The generateAll Sequence

`generateAll()` executes a fixed, ordered pipeline. The ordering is not incidental — it mirrors the dependency direction of the generated code, from leaf data types up to the wiring that references them. Step 4 (datasources) is intentionally a no-op placeholder inside the orchestrator: the comment documents that real datasource generation groups queries/mutations by domain area and is driven elsewhere, not by this method. This is a crucial boundary, covered in detail below.

| Step | Method | Generator | Source types | Output |
|------|--------|-----------|--------------|--------|
| 1 | `_generateEntities` | `EntityGenerator` | `schema.getObjectTypes()` | `entities/<snake>.dart` |
| 2 | `_generateDtos` | `DtoGenerator` | `schema.getInputTypes()` | `dto/<snake>.dart` |
| 3 | `_generateUnions` | `UnionGenerator` | `schema.getUnionTypes()` | `unions/<snake>.dart` |
| 4 | *(datasources)* | — | grouped by domain | *delegated elsewhere* |
| 5 | `_generateDiRegistrations` | `DiGenerator` | query-returning object types | `graphql_di.dart` |

Two details make the sequence robust. First, `_generateEntities` explicitly skips introspection types whose names start with `__`, so the schema's meta-types never leak into generated code. Second, `_generateDiRegistrations` walks the query root's fields, unwraps each field's `innerType`, and registers only `GraphQLObjectType` results — deduplicating by type name via a `seen` set — so scalars, enums, and unions are excluded and each object type is registered once. The resulting `List<DiRegistration>` is handed to `DiGenerator.generate`, which emits a `configureGraphqlDi()` function.

Sources: [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L31-L111)

## Output Layout and Naming Conventions

The pipeline writes into a predictable tree rooted at `outputDir`. Every file name is derived from the GraphQL type name through a private `_snakeCase` helper that correctly handles acronyms and consecutive uppercase letters — `ProductID → product_id`, `SKU → sku`, `HTTPRequest → http_request` — using a two-branch regular expression that inserts an underscore before an uppercase letter following a lowercase/digit, or before the last uppercase in a run. The DI file is the single exception: it is a fixed `graphql_di.dart` at the output root rather than a per-type file.

```text
lib/graphql/                # --output root
├── entities/
│   ├── product.dart        # $Product (fromJson/toJson)
│   └── order.dart
├── dto/
│   └── product_list_options.dart
├── unions/
│   └── add_item_to_order_result.dart   # sealed, __typename dispatch
└── graphql_di.dart         # configureGraphqlDi()
```

Sources: [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L50-L123), [golden_test.dart](test/golden_test.dart#L99-L131)

## Force, Skip, and Idempotency

All writes funnel through a single private `_writeFile(path, content)` method, which centralizes the pipeline's idempotency policy. When `force` is `false` and the target file already exists, the write is silently skipped — the method returns before touching the filesystem — so re-running the generator preserves hand-edited files. When `force` is `true`, the file is created (recursively, with parent directories) and overwritten. Because `generatedFiles.add(...)` is called by the callers *after* `_writeFile` returns regardless of whether a write occurred, the reported file count reflects the artifacts the pipeline *intended* to produce for the slice, not strictly the bytes it wrote on this run. This makes the orchestrator safe to run repeatedly in CI without clobbering local changes, while `--force` provides an explicit escape hatch.

Sources: [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L28-L29), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L113-L121)

## Where the Pipeline Stops and Other Generators Take Over

The orchestrator deliberately stops at data types and DI. The runtime-facing artifacts — remote datasources with `query`/`mutation`/`subscription` methods, the compiled `documents.dart` of `DocumentNode` constants, and the non-destructive `.graphql` file preserver — are produced by *separate* generators that the broader `zfa build` / `zfa make` tooling invokes. `DatasourceGenerator` emits `$<Name>Datasource` classes that import a generated `documents.dart` rather than inlining `gql(...)` strings; `DocumentsDartGenerator` scans a directory of `.graphql` files and compiles them into `DocumentNode` constants; and `GqlFilePreserver` decides whether an existing `.graphql` file should be preserved, overwritten, or generated based on schema validation. Understanding this seam is essential: the slice pipeline builds the *type and wiring foundation*, and these generators build the *operational surface* on top of it.

| Concern | Owned by | Cross-reference |
|---------|----------|-----------------|
| Datasource methods & `SignalResult` | `DatasourceGenerator` | [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods) |
| Sealed union dispatch & error mapping | `UnionGenerator` / `UnionResultHandler` | [Sealed Union Mapping and Structured Error Dispatch](12-sealed-union-mapping-and-structured-error-dispatch) |
| DI registration body | `DiGenerator` | [Dependency Injection Registration Generation](13-dependency-injection-registration-generation) |
| Type mapping & naming | `TypeMapper` / `NamingUtils` | [Schema Type Mapping and Identifier Naming Conventions](14-schema-type-mapping-and-identifier-naming-conventions) |
| `.graphql` → `documents.dart` | `DocumentsDartGenerator` | [Compiling DocumentNode Constants and Duplicate Detection](18-compiling-documentnode-constants-and-duplicate-detection) |
| Non-destructive `.graphql` handling | `GqlFilePreserver` | [Non-Destructive Document Preservation and Unvalidated Fallbacks](17-non-destructive-document-preservation-and-unvalidated-fallbacks) |

Sources: [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L42-L48), [datasource_generator.dart](lib/src/datasource_generator.dart#L7-L98), [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L9-L27), [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L7-L20)

## Verifying the Pipeline

The pipeline's contract is pinned by golden tests that construct an in-memory `GraphQLSchema` (with a `Query` root, a `Product` entity, a `ProductListOptions` input, and an `AddItemToOrderResult` union), run `generateAll()` into a temp directory, and assert both the emitted file paths and their key contents — `$Product` with `fromJson`/`toJson`, `$ProductListOptions`, a `sealed` union referencing `__typename`, and a `graphql_di.dart` containing `configureGraphqlDi` and `ZuraffaContainer`. A second test confirms nullability propagation (`final String id` vs `final String? description`). Because the tests exercise the orchestrator directly rather than the CLI, they validate the sequencing and layout logic in isolation from argument parsing.

Sources: [golden_test.dart](test/golden_test.dart#L16-L165)

## Suggested Next Steps

To go deeper from this architectural spine, follow the catalog: [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods) for the operational methods the pipeline defers, [Dependency Injection Registration Generation](13-dependency-injection-registration-generation) for the body of `graphql_di.dart`, and [Schema Type Mapping and Identifier Naming Conventions](14-schema-type-mapping-and-identifier-naming-conventions) for how `TypeMapper` and the snake_case rules shape every emitted identifier. For the command surface that drives this pipeline, see [CLI Commands and the Standalone Executable Entrypoint](19-cli-commands-and-the-standalone-executable-entrypoint).