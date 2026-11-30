This page is the hands-on middle of the Getting Started track. You already have the GraphQL capability enabled and the companion package resolved ([Enabling the GraphQL Capability and Sibling Core Setup](3-enabling-the-graphql-capability-and-sibling-core-setup)); what you do not yet have is *code*. A **full-stack slice** is the set of Dart files that one GraphQL schema produces in a single command run: data classes for your object types, DTOs for your input types, sealed classes for your unions, and a dependency-injection file that wires the whole thing into `ZuraffaContainer`. By the end of this page you will have run that command, know which file answers which GraphQL question, and understand exactly what happens when you run it a second time. The internals of each generator are deliberately out of scope here — they live in the Deep Dive group [Schema-Driven Code Generation](10-the-full-stack-slice-generation-pipeline).

Sources: [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L6-L48), [lib/zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L9-L21)

## What the Slice Contains

Everything starts from one in-memory `GraphQLSchema` object and one method call, `generateAll()`. That method walks the schema four times — once per artifact family — and writes a file for every type it finds, skipping introspection types whose names begin with `__`. The diagram below shows the mapping; read it left to right, from the schema to the file that lands on your disk.

```mermaid
graph LR
    S["GraphQLSchema"] --> O["SliceOrchestrator.generateAll"]
    O --> E["entities/ - OBJECT types"]
    O --> D["dto/ - INPUT types"]
    O --> U["unions/ - UNION types"]
    O --> I["graphql_di.dart - from Query fields"]
```

Sources: [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L32-L111)

| Schema construct | Directory | File name | Dart identifier you will import |
|---|---|---|---|
| `type Product` (OBJECT) | `entities/` | `product.dart` | `$Product` |
| `input ProductListOptions` (INPUT) | `dto/` | `product_list_options.dart` | `$ProductListOptions` |
| `union AddItemToOrderResult` | `unions/` | `add_item_to_order_result.dart` | `$$AddItemToOrderResult` (a `sealed class`) |
| Root `Query` field return type | project root of the output dir | `graphql_di.dart` | `configureGraphqlDi()` |
| Datasource for a query type | `datasources/` | `product_datasource.dart` | `$ProductDatasource` |

Sources: [test/golden_test.dart](test/golden_test.dart#L99-L131), [test/track_3_4_golden_test.dart](test/track_3_4_golden_test.dart#L74-L98), [lib/src/di_generator.dart](lib/src/di_generator.dart#L61-L64)

Two conventions in that table are worth internalising early, because they explain every symbol you will see later. File names are **snake_case**, produced by a converter that handles acronyms properly — `ProductID` becomes `product_id`, `SKU` becomes `sku`, `HTTPRequest` becomes `http_request`. Class names carry a **sigil prefix**: one `$` for entities and DTOs, two for unions, one `$` plus a `Datasource` suffix for datasources. The prefix keeps generated code from colliding with schema type names and with hand-written domain classes.

Sources: [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L123-L136), [lib/src/di_generator.dart](lib/src/di_generator.dart#L129-L142)

One honest caveat before you run anything: `generateAll()` emits entities, DTOs, unions, and the DI file — the datasource step is present in the orchestrator only as a comment noting that grouping operations by domain area is not implemented there. The generated `graphql_di.dart` nevertheless imports `datasources/…_datasource.dart` and `repositories/…_repository.dart` for every registration. Treat those two directories as the seam where the slice meets the rest of your app, and see [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods) for how they are produced.

Sources: [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L42-L47), [lib/src/di_generator.dart](lib/src/di_generator.dart#L24-L33)

## Step 0 — Point the Generator at a Schema

The command needs a schema from exactly one of two places, and it is strict about it: if neither `--schema` nor `--endpoint` is supplied, it prints `Provide --schema or --endpoint` and exits through a usage error.

| Source | Flag | What the command does | Best for |
|---|---|---|---|
| Local introspection JSON | `--schema=schema.json` (`-s`) | Reads the file, JSON-decodes it, and hands the map to `SchemaParser.parse` | Offline work, CI, reproducible builds |
| Live server | `--endpoint=https://api.example.com/graphql` (`-e`) | Loads through `SchemaCache` rooted at `.zfa_cache`, optionally forcing a refresh | Exploring an API you can reach |
| Neither | — | `Provide --schema or --endpoint`, raised as a `UsageException` | — |

Sources: [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L44-L88), [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L107-L116)

Note the shape of the `--schema` payload: the file content is passed straight to `jsonDecode` before parsing, so this flag expects the **JSON introspection result**, not hand-written SDL text. If your file starts with `type Product {`, the run will fail at decode time. Also note that a missing schema path is reported twice — once as a readable `Error: Schema file not found: …` on stderr, and once as the usage exception that carries the same message.

Sources: [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L70-L88)

## The Run, End to End

The flowchart below is the whole decision tree of a single `zfa graphql generate` invocation. Follow it once and the console output in the next section will hold no surprises.

```mermaid
flowchart TD
    A["zfa graphql generate"] --> B{"--schema supplied?"}
    B -->|yes| C{"file exists?"}
    C -->|no| X["stderr: Schema file not found"]
    C -->|yes| D["read file, jsonDecode, SchemaParser.parse"]
    B -->|no| E{"--endpoint supplied?"}
    E -->|no| Y["UsageException: Provide --schema or --endpoint"]
    E -->|yes| F["SchemaCache in .zfa_cache, honour --force"]
    D --> G["SliceOrchestrator.generateAll"]
    F --> G
    G --> H["entities from OBJECT types"]
    H --> I["dto from INPUT types"]
    I --> J["unions from UNION types"]
    J --> K["graphql_di.dart from Query fields"]
    K --> L["print generated file list"]
```

Sources: [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L60-L106), [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L32-L48)

## Step 1 — Run the Command

From your Zuraffa project root, with the capability enabled:

```bash
zfa graphql generate --schema=schema.json --output=lib/graphql
```

You do not call this package's binary directly. The core CLI forwards the invocation verbatim into `bin/zuraffa_graphql.dart`, which mounts the same `generate` subcommand — that hand-off is described in [Enabling the GraphQL Capability and Sibling Core Setup](3-enabling-the-graphql-capability-and-sibling-core-setup).

Sources: [bin/zuraffa_graphql.dart](bin/zuraffa_graphql.dart#L4-L17), [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L24-L39)

A successful run prints a banner, the schema size, and then the file list:

```text
🚀 Generating full-stack code from GraphQL schema...
   Schema: 7 types
✅ Generated 4 files:
   lib/graphql/entities/product.dart
   lib/graphql/dto/product_list_options.dart
   lib/graphql/unions/add_item_to_order_result.dart
   lib/graphql/graphql_di.dart
```

Sources: [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L90-L106)

Read that list carefully on your *second* run. The orchestrator collects a path into its `generatedFiles` list after every write attempt, while the write itself is skipped for any file that already exists and `--force` was not passed. So the printed list is "files this run targeted", not "files this run created" — an identical list on a re-run means everything was preserved, which is the intended behaviour.

Sources: [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L28-L29), [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L50-L61), [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L113-L121)

## Step 2 — Read the Output Tree

With `--output=lib/graphql` (the default, so you can omit it) your project gains this shape:

```text
lib/graphql/
├── entities/                       # OBJECT types → data classes
│   ├── product.dart                #   class $Product { fromJson, toJson }
│   └── order.dart
├── dto/                            # INPUT types → request DTOs
│   └── product_list_options.dart   #   class $ProductListOptions { toJson }
├── unions/                         # UNION types → sealed hierarchies
│   └── add_item_to_order_result.dart
└── graphql_di.dart                 # configureGraphqlDi() registrations
```

Sources: [test/golden_test.dart](test/golden_test.dart#L16-L131), [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L50-L111)

The DI file is the one artifact that sits at the root of the output directory rather than in a subfolder, and it is generated from a narrower rule than the others: the orchestrator inspects the schema's `Query` type, keeps only fields whose return type unwraps to an object type, de-duplicates by type name, and registers one datasource-plus-repository pair per surviving type. Scalars, enums, unions, and anything reachable only through a mutation therefore produce no registration.

Sources: [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L87-L111)

## Step 3 — Match Schema Declarations to Generated Code

The fastest way to build intuition is to read one schema declaration and its output side by side. Given an entity with one non-null and one nullable field, the generator preserves nullability exactly — `ID!` becomes `final String id`, `String` becomes `final String? description`.

| Schema declares | You get |
|---|---|
| `type Product { id: ID!, name: String! }` | `entities/product.dart` with `class $Product`, `fromJson`, `toJson` |
| `input ProductListOptions { take: Int }` | `dto/product_list_options.dart` with `class $ProductListOptions` and `toJson` |
| `union AddItemToOrderResult = Order \| OrderModificationError` | `unions/add_item_to_order_result.dart`, a `sealed` class dispatching on `__typename` |
| `product(id: ID!): Product!` on `Query` | A `$Product` registration inside `configureGraphqlDi()` |

Sources: [test/golden_test.dart](test/golden_test.dart#L16-L165), [test/track_3_4_golden_test.dart](test/track_3_4_golden_test.dart#L88-L98)

```dart
// lib/graphql/entities/product.dart  (shape, after generation)
class $Product {
  final String id;          // ID!  → non-nullable
  final String? description; // String → nullable
  factory $Product.fromJson(Map<String, dynamic> json) => …;
  Map<String, dynamic> toJson() => …;
}
```

Sources: [test/golden_test.dart](test/golden_test.dart#L133-L165)

## Step 4 — Regenerate Without Losing Work

Regeneration is deliberately non-destructive, and the rule is simple: **an existing file is never touched unless you pass `--force`**. The same flag does double duty — it forces a schema refresh when you are loading from an endpoint, and it enables overwriting when writing files.

| Situation | Flag | Result |
|---|---|---|
| First run | — | All four artifact families written |
| Re-run, files unchanged | — | Every file skipped; list still printed |
| Schema evolved, want new types | — | New types written, existing files kept as-is |
| You edited a generated file and want it back | `--force` (`-f`) | All targeted files overwritten |
| Loading from endpoint, cache is stale | `--force` | Schema cache refreshed, then files overwritten |

Sources: [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L44-L66), [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L113-L121)

Your hand-written `.graphql` documents get an even stronger guarantee, because they are the one artifact you are expected to edit. When the toolchain regenerates a document it first asks `GqlFilePreserver` what to do, and the answer depends on validity rather than mere existence: a missing file is generated, `--force` overwrites, a file carrying an `# UNVALIDATED` header is overwritten so a real schema can validate it, a file that still validates against the schema is **preserved with your edits intact**, and a file that no longer validates is replaced.

Sources: [lib/src/preservers/gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L7-L64)

Those `.graphql` files are not consumed directly by generated datasources. They are compiled into a single `documents.dart` of `DocumentNode` constants — named `<camelCase>Document`, with duplicate names across directories treated as a hard error — and the generated code imports that file instead of inlining query strings. Compiling and duplicate detection are covered in [Compiling DocumentNode Constants and Duplicate Detection](18-compiling-documentnode-constants-and-duplicate-detection); preservation semantics in [Non-Destructive Document Preservation and Unvalidated Fallbacks](17-non-destructive-document-preservation-and-unvalidated-fallbacks).

Sources: [lib/src/gql/documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L9-L61), [lib/src/gql/naming_utils.dart](lib/src/gql/naming_utils.dart#L44-L74)

## Step 5 — Verify the Slice

Formatting and static analysis are the project's own quality gate, so run them on the output directory the same way CI runs them on `lib` and `test`:

```bash
dart format lib/graphql
dart analyze lib/graphql
```

Sources: [.github/workflows/ci.yml](.github/workflows/ci.yml#L32-L36)

Expect analysis to complain about the unresolved `datasources/` and `repositories/` imports inside `graphql_di.dart` until those directories exist — that is the seam described in Step 0, not a generator defect. Entities, DTOs, and unions analyse cleanly on their own, and the golden tests assert exactly that: correct file names, correct class names, `fromJson`/`toJson` present, `sealed` unions keyed on `__typename`, and a `configureGraphqlDi` that references `ZuraffaContainer`.

Sources: [test/golden_test.dart](test/golden_test.dart#L99-L131), [lib/src/di_generator.dart](lib/src/di_generator.dart#L35-L59)

## Troubleshooting

| Symptom | Likely cause | What to do |
|---|---|---|
| `Error: Schema file not found: …` | Wrong path, or path relative to a different cwd | Re-run with a path relative to the project root |
| Decode failure on a `.graphql`/SDL file | `--schema` expects introspection **JSON** | Export introspection JSON from your server, or switch to `--endpoint` |
| `Provide --schema or --endpoint` | Neither source supplied | Add one of the two flags |
| `❌ Error: …` with no detail | Default error reporting | Re-run with `--verbose` for the full stack trace |
| Non-zero exit after the error | Any non-usage failure sets `exitCode = 1` | Fix the underlying error; the code is intentional |
| Re-run printed the same file list but nothing changed | Files exist and `--force` was absent | Expected; pass `--force` to overwrite |
| `graphql_di.dart` has unresolved imports | Datasources/repositories are not emitted by `generateAll()` | Add those directories, see [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods) |
| A type you care about has no DI registration | Only object types returned by root `Query` fields are registered | Check the field's return type, or register it by hand |

Sources: [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L68-L116), [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L91-L121)

## Next Steps

With a slice on disk, continue in this order:

1. **[Configuring Client Endpoints, Headers, and Application Initialization](5-configuring-client-endpoints-headers-and-application-initialization)** — make the generated code actually talk to a server.
2. **[The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline)** — the orchestrator's four passes in architectural detail.
3. **[Dependency Injection Registration Generation](13-dependency-injection-registration-generation)** — close the `datasources/`+`repositories/` gap from Step 5.
4. **[Schema Type Mapping and Identifier Naming Conventions](14-schema-type-mapping-and-identifier-naming-conventions)** — the full type table behind the `$`/`$$` conventions.
5. **[Schema Validation and Variable Type Verification](16-schema-validation-and-variable-type-verification)** — why the preserver decided to keep or replace your document.