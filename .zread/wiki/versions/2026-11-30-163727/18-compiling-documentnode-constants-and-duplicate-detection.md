Every generated GraphQL datasource needs a parsed `DocumentNode` to hand to the client at runtime, but hand-writing `gql(r'''...''')` literals inside every method is error-prone and impossible to keep in sync with the `.graphql` files on disk. This page documents the final stage of the GraphQL tooling pipeline: **`DocumentsDartGenerator`**, which scans a directory of `.graphql` files and compiles them into a single `documents.dart` file of top-level `DocumentNode` constants — while enforcing a **deterministic, collision-safe naming scheme** that actively detects and rejects duplicate variable names produced from different directories. Understanding this stage closes the loop between the AST builder, the validator, and the [Non-Destructive Document Preservation and Unvalidated Fallbacks](17-non-destructive-document-preservation-and-unvalidated-fallbacks) layer, showing how raw schema text becomes a first-class Dart constant consumed by generated datasources.

Sources: [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L9-L20)

## Position in the Compilation Pipeline

`DocumentsDartGenerator` is the terminal compiler in the schema-driven generation flow. It does not build documents from schema metadata (that is the job of the AST builder covered in [AST-Based GraphQL Document Construction](15-ast-based-graphql-document-construction)); instead it consumes the already-written `.graphql` files and turns each one into a `final DocumentNode` constant. The generated `documents.dart` is then imported by the remote datasource generator rather than inlining query strings, which is what allows a single source of truth to drive every query, mutation, and subscription method.

The diagram below traces a `.graphql` file from disk through compilation to consumption. The prerequisite concept is that `gql(...)` (from `package:gql/language.dart`) parses a raw GraphQL string into a `DocumentNode` (from `package:gql/ast.dart`) at constant-initialization time, so each generated top-level `final` is a ready-to-use parsed document.

```mermaid
flowchart LR
    A[".graphql files<br/>(get_product.graphql, ...)"] --> B["DocumentsDartGenerator.generate()"]
    B --> C["Scan + sort paths"]
    C --> D["Derive camelCase name<br/>NamingUtils.documentVarName"]
    D --> E{"seenVarNames<br/>contains name?"}
    E -- "yes" --> F["throw StateError<br/>Duplicate detected"]
    E -- "no" --> G["Emit final field<br/>= gql(r'''...''')"]
    G --> H["documents.dart<br/>(formatted)"]
    H --> I["DatasourceGenerator<br/>imports documents.dart"]
    I --> J["$ProductDatasource<br/>document: productDocument"]
```

Sources: [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L26-L107), [datasource_generator.dart](lib/src/datasource_generator.dart#L94-L98)

## Scanning and Deterministic Ordering

Compilation begins by asserting the target directory exists and then collecting every `.graphql` file recursively. The generator deliberately performs a **two-phase** collection — first gathering all files into a list, then sorting by absolute path — so that the emitted order of constants is stable across machines and runs. Deterministic ordering matters here for two reasons: it keeps the generated file diff-friendly under version control, and it makes the duplicate-detection pass reproducible, since the "current file" reported on a collision is always the lexicographically later path.

Sources: [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L27-L42)

## Deriving the Constant Name

Each file's base name is transformed into a camelCase Dart identifier by `NamingUtils.documentVarName`, then suffixed with the literal `Document` to form the constant name (for example `get_product.graphql` → `getProductDocument`). The transformation is intentionally **pure and deterministic** — the same input always yields the same output — because the duplicate detector relies on that stability to reason about collisions. The rules normalize separators, casing, and extensions into one canonical form, which is what allows files as different as `get_todo.graphql`, `get-todo.graphql`, and `GetTodo` to be recognized as producing the *same* identifier.

The table below summarizes the canonicalization rules and representative input/output pairs, all of which are exercised by the naming test suite.

| Input file name | Rule applied | Resulting constant |
| --- | --- | --- |
| `get_todo` | snake_case → camelCase | `getTodoDocument` |
| `user_by_id` | multi-segment title-casing | `userByIdDocument` |
| `getTodo` | single segment, first char lowered | `getTodoDocument` |
| `GetTodo` | single segment, first char lowered | `getTodoDocument` |
| `get-todo` | non-alphanumeric → separator | `getTodoDocument` |
| `get.todo.graphql` | extension stripped, dot → separator | `getTodoDocument` |
| `MyHTTPServer` | single segment, internal casing preserved | `myHTTPServerDocument` |
| `___` / `---` | separators only → empty | `Document` |

Sources: [naming_utils.dart](lib/src/gql/naming_utils.dart#L16-L74), [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L47-L49)

## Duplicate Detection

Because the name derivation is many-to-one (multiple distinct file names can collapse to the same camelCase identifier), the generator guards against collisions with a `seenVarNames` set. As each file is processed, its computed `varName` is checked against the set *before* being added; a repeat triggers a `StateError` that names the offending variable, explains that files from different directories collided, and prints the current file path so the developer can rename one of them. This is a **fail-fast** design: rather than emitting two top-level constants with the same name (which would produce uncompilable Dart), compilation aborts with an actionable message.

```mermaid
flowchart TD
    A["For each .graphql file"] --> B["varName = documentVarName(fileName) + 'Document'"]
    B --> C{"seenVarNames.contains(varName)?"}
    C -- "true" --> D["throw StateError<br/>'Duplicate document variable name ...'"]
    C -- "false" --> E["seenVarNames.add(varName)"]
    E --> F["Continue to emit field"]
```

Sources: [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L44-L61)

## Emitting the DocumentNode Constant

For each surviving file, the generator reads the raw text, strips any leading `#` comment lines, and emits a `code_builder` `Field` that is `final`, typed as `DocumentNode`, and assigned the result of a `gql(...)` call. The string is emitted as a **raw** literal (`cb.literalString(cleanContent, raw: true)` → `r'''...'''`), which preserves backslashes and quotes in the GraphQL source verbatim and avoids escape-sequence corruption. Stripping `#` lines is the mechanism that removes the `# UNVALIDATED` and `# GENERATED` header comments (added by the serializer and preserver layers) so they never leak into the compiled constant.

The surrounding library is assembled with two imports — `package:gql/ast.dart` (showing `DocumentNode`) and `package:gql/language.dart` (showing `gql`) — plus a `GENERATED CODE — DO NOT EDIT BY HAND` banner, and the whole output is run through `DartFormatter` for canonical formatting. The `generateAndWrite` convenience method wraps `generate` and writes the formatted string to `outputPath`, creating parent directories as needed.

Sources: [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L63-L118)

## Consuming the Compiled Constants

The generated `documents.dart` is not an end in itself; it is the shared dependency that generated datasources import. `DatasourceGenerator` accepts a `documentsImportPath` (defaulting to `graphql/documents.dart`) and, when at least one query, mutation, or enabled subscription references a document, adds the import and passes the derived constant name (via the same `NamingUtils.documentVarName(...) + 'Document'` convention) into each method as `document: <name>Document`. This guarantees the datasource and the constants file agree on names by construction, and it eliminates inline `gql(r'''...''')` strings from generated datasources — the golden test asserts exactly that no inline literal remains.

Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L41-L98), [datasource_generator.dart](lib/src/datasource_generator.dart#L572-L574)

## Verification and Regression Coverage

Two test surfaces lock this behavior in place. The naming suite verifies determinism (same input → same output) and collision-safety (distinct inputs → distinct outputs), which are the preconditions the duplicate detector depends on. The Track 3.5 golden test drives the full path: it writes two `.graphql` files, runs `DocumentsDartGenerator.generate`, and asserts the output contains `getProductDocument`, `updateProductDocument`, `DocumentNode`, `gql(`, and the `GENERATED CODE` / `DO NOT EDIT BY HAND` banner — then separately asserts the datasource imports `graphql/documents.dart` and references `productDocument` with no inline `gql(r'''`.

Sources: [naming_utils_test.dart](test/naming_utils_test.dart#L42-L66), [track_3_5_golden_test.dart](test/track_3_5_golden_test.dart#L60-L133)

## Where to Go Next

Having compiled the `.graphql` files into `DocumentNode` constants, the natural next step is to see how those constants flow into concrete method bodies — continue to [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods) and [Dependency Injection Registration Generation](13-dependency-injection-registration-generation). For the upstream stages that produce the `.graphql` files this page consumes, revisit [AST-Based GraphQL Document Construction](15-ast-based-graphql-document-construction) and [Non-Destructive Document Preservation and Unvalidated Fallbacks](17-non-destructive-document-preservation-and-unvalidated-fallbacks). To understand how the identifier conventions here relate to the broader schema-type mapping, see [Schema Type Mapping and Identifier Naming Conventions](14-schema-type-mapping-and-identifier-naming-conventions).