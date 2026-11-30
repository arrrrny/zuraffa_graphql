GraphQL `UNION` types are the schema's mechanism for expressing that an operation may return one of several heterogeneous shapes — typically a success entity alongside one or more typed error variants. This page documents how `zuraffa_graphql` turns that polymorphic wire contract into two coordinated Dart artifacts: a **sealed class hierarchy** generated once per union, and a **structured error-dispatch layer** emitted into each union-returning datasource method. The scope is the code-generation logic that produces `__typename`-driven factories and the runtime category-to-`AppFailure` mapping; the client runtime and document tooling are covered on their own pages.

The design rests on a single principle: **the `__typename` discriminator is the single source of truth** for both variant construction and error classification. Every generated artifact — the sealed base's `fromJson` factory and the datasource's dispatch block — reads the same field, so success unwrapping and error routing can never diverge.

Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L7-L45), [union_generator.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/codegen/union_generator.dart#L5-L13)

## Two-Layer Architecture

Union handling is split across two packages. The **core `zuraffa` package** owns the reusable generators (`UnionGenerator`, `UnionResultHandler`, `ErrorMappingConfig`, `zorphyType`), while **`zuraffa_graphql`** owns the datasource generator that consumes them and the orchestrator that sequences union-file emission. This separation lets the sealed-class and error-taxonomy machinery be shared by any codegen consumer, while the GraphQL-slice pipeline stays in the companion package.

```mermaid
graph TD
    Schema["GraphQLSchema<br/>UNION types"] --> Orch["SliceOrchestrator._generateUnions"]
    Schema --> DSGen["DatasourceGenerator.generate"]
    Orch --> UG["UnionGenerator.generate<br/>(core zuraffa)"]
    UG --> UnionFile["unions/*.dart<br/>sealed $$Union + fromJson"]
    DSGen --> HasUnion{"hasUnionOperation?"}
    HasUnion -->|errorConfig set| Handler["UnionResultHandler<br/>_errorConfig + _mapError + dispatch"]
    HasUnion -->|no errorConfig| Direct["Direct unwrap<br/>$$Union.fromJson(data)"]
    Handler --> DSFile["datasource method body"]
    Direct --> DSFile
    UnionFile -.->|imported by| DSFile
```

The orchestrator walks `schema.getUnionTypes()` and writes one sealed-hierarchy file per union into the `unions/` subdirectory, reusing the same snake-case naming as entities and DTOs. The datasource generator independently detects union-returning queries and mutations and, at code-generation time, decides which dispatch strategy to bake in. The two layers meet only at the generated `$$Union.fromJson` call, which the datasource invokes on the success path.

Sources: [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L75-L85), [datasource_generator.dart](lib/src/datasource_generator.dart#L58-L69), [golden_test.dart](test/golden_test.dart#L116-L123)

## Sealed Union Generation

`UnionGenerator` emits a `sealed class $$<UnionName>` whose variants are **not duplicated** — for every possible type that is a `GraphQLObjectType`, the generator adds an `import '../entities/<snake>.dart'` directive and relies on the already-generated entity class as the variant. This entity-reuse is what keeps the sealed hierarchy thin: the union file contains only the base class and its factory, while the concrete variants live with their entity definitions.

The factory constructor is the heart of the mapping. It reads `json['__typename']`, throws `ArgumentError('Missing __typename in union JSON')` when absent, then `switch`es over `unionType.possibleTypes`, delegating each case to `$<TypeName>.fromJson(json)` and throwing on an unknown discriminator. Because `code_builder` 4.11.1's `ClassModifier` has no `sealed` member, the base is declared `abstract` and then upgraded to `sealed` via a single `replaceFirst` on the raw emitted string before formatting — a precise, verifiable transformation rather than a post-hoc guess.

| Generated Element | Purpose | Verified By |
|---|---|---|
| `sealed class $$Union` | Exhaustive variant set for `switch` | `code.contains('sealed class $$AddItemToOrderResult')` |
| `factory $$.fromJson` | `__typename` dispatch to variants | `case 'Order':` / `case 'InsufficientStockError':` |
| Entity imports | Variant reuse, no duplication | `import '../entities/order.dart';` |
| Missing-typename guard | Fail-closed on malformed payloads | `Missing __typename in union JSON` |

Sources: [union_generator.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/codegen/union_generator.dart#L21-L135), [track_3_4_golden_test.dart](test/track_3_4_golden_test.dart#L74-L98)

## Structured Error Dispatch Configuration

The dispatch layer is parameterized by `ErrorMappingConfig`, a table that classifies each GraphQL type name into an `AppFailure` **category**: `success`, `business`, `session`, `validation`, `network`, or `unknown`. It carries two maps — `globalMappings` (type name → category) and `perOperationMappings` (field name → {type name → category}) — and can be parsed directly from a `.zfa.json` `graphql.errorMapping` section via `ErrorMappingConfig.fromJson`.

Classification is a strict four-step resolution, evaluated in order by `getCategory`:

```mermaid
graph LR
    A["getCategory(type, op)"] --> B{"perOperation[op][type]?"}
    B -->|hit| R1["return category"]
    B -->|miss| C{"global[type]?"}
    C -->|hit| R2["return category"]
    C -->|miss| D{"name endsWith 'Error'?"}
    D -->|yes| E["global['*Error'] ?? 'unknown'"]
    D -->|no| F["'success'"]
```

The wildcard `*Error` entry is the fallback for any unmapped variant whose name ends in `Error`, defaulting to `unknown` when no wildcard is configured. Crucially, **any variant not ending in `Error` and not explicitly mapped is treated as `success`** — this is what lets a union mix an `Order` success type with `InsufficientStockError`/`OrderModificationError` error types without enumerating the success case. `isError` is simply `getCategory(...) != 'success'`.

Sources: [error_mapping_config.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/codegen/error_mapping_config.dart#L31-L105), [track_3_4_golden_test.dart](test/track_3_4_golden_test.dart#L217-L230)

### Category to AppFailure Projection

`toFailure` projects the resolved category onto the sealed `AppFailure` taxonomy, always preserving the original GraphQL type name as `AppFailure.code` so callers can distinguish `InsufficientStockError` from `NegativeQuantityError` even when both map to `business`. Note the deliberate collapse: `business` and `validation` both become `ValidationFailure`.

| Category | Emitted `AppFailure` | Rationale |
|---|---|---|
| `business` / `validation` | `ValidationFailure(msg, code: typeName)` | Domain rule violations surface as validation |
| `session` | `UnauthorizedFailure(msg, code: typeName)` | Auth/session invalidity |
| `network` | `NetworkFailure(msg, code: typeName)` | Connectivity classes |
| `unknown` / any other | `UnknownFailure(msg, code: typeName)` | Fail-safe default |

Sources: [error_mapping_config.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/codegen/error_mapping_config.dart#L107-L126), [failure.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/core/failure.dart#L36-L51)

## Datasource Integration and the Two Dispatch Modes

`DatasourceGenerator` decides at generation time whether a union operation exists (`returnType.innerType is GraphQLUnionType && !isList`) and, if so, whether an `errorConfig` was supplied. This produces **two distinct emitted bodies** from the same `_buildUnionHandler` entry point. The return generic is computed by `zorphyType`, which upgrades a union reference to the double-dollar `$$Union` class name while leaving scalars, enums, lists, and nullability intact.

| Aspect | With `errorConfig` | Without `errorConfig` |
|---|---|---|
| `_errorConfig` field | Emitted (baked literal) | Absent |
| `_mapError` helper | Emitted | Absent |
| Error variants | Routed to `SignalResult.failure(AppFailure)` | Wrapped into the sealed union as data |
| Success variant | `$$Union.fromJson(data)` → `success` | `$$Union.fromJson(data)` → `success` |
| Missing `__typename` | `ServerFailure('Missing __typename in union result')` | Same guard |

In the **error-configured** path, `UnionResultHandler.buildHandler` emits a block that: extracts `result.data?['<field>']`, returns `ServerFailure('No data returned')` when null, reads `__typename`, returns `ServerFailure('Missing __typename in union result')` when absent, then calls `_errorConfig.isError(typename, operationName: '<field>')` — returning `_mapError(...)` on error variants and falling through to `$$Union.fromJson(data)` on success. The `_errorConfig` field is initialized from a rendered `ErrorMappingConfig(...)` literal so the `.zfa.json` mappings take effect at runtime, and `_mapError` reads the variant's optional `message` before delegating to `toFailure`.

In the **non-configured** path, `_buildUnionHandler` skips all error machinery and simply unwraps the sealed union directly — the union's own variants carry the error types as ordinary data, and no `AppFailure` projection occurs. Both paths are locked down by golden tests asserting the presence (or absence) of `_errorConfig`, `_mapError`, and the `SignalResult<$$Union>.success/failure` shapes.

Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L183-L193), [datasource_generator.dart](lib/src/datasource_generator.dart#L389-L454), [union_result_handler.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/codegen/union_result_handler.dart#L110-L172), [codegen_types.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/codegen/codegen_types.dart#L10-L21)

### End-to-End Flow

```mermaid
sequenceDiagram
    participant M as Generated Method
    participant C as GraphQLClient
    participant D as result.data
    participant EC as _errorConfig
    participant U as $$Union
    M->>C: query/mutate(document, variables)
    C-->>M: result
    M->>D: data['field'] as Map?
    alt data == null
        M-->>M: ServerFailure('No data returned')
    else __typename == null
        M-->>M: ServerFailure('Missing __typename...')
    else isError(typename)
        M->>EC: isError(typename, op)
        EC-->>M: true
        M->>EC: _mapError → toFailure(category)
        M-->>M: SignalResult.failure(AppFailure)
    else success variant
        M->>U: $$Union.fromJson(data)
        U-->>M: sealed instance
        M-->>M: SignalResult.success(entity)
    end
```

## Verification and Boundaries

The behavior is pinned by `test/track_3_4_golden_test.dart`, which asserts the sealed hierarchy dispatch, the error-configured mutation mapping to `AppFailure`, the direct-unwrap fallback, and the wildcard resolution order. At the orchestrator level, `test/golden_test.dart` confirms that generated union files contain both `sealed` and `__typename`. One architectural boundary worth noting: the CLI `generate` command drives `SliceOrchestrator`, which emits union files but does not itself thread an `ErrorMappingConfig` into datasource generation — the `errorConfig` path is a library-level capability exercised programmatically and through golden tests rather than wired through the CLI in this revision.

Sources: [track_3_4_golden_test.dart](test/track_3_4_golden_test.dart#L100-L231), [golden_test.dart](test/golden_test.dart#L116-L123), [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L92-L98)

## Where to Go Next

The sealed union files and datasources described here are sequenced by the broader pipeline documented in [The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline), and the `SignalResult` return shape is produced by the methods detailed in [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods). For how the `$`-prefixed class names and snake-case file names are derived, see [Schema Type Mapping and Identifier Naming Conventions](14-schema-type-mapping-and-identifier-naming-conventions); for the DI registration of the generated datasources, continue to [Dependency Injection Registration Generation](13-dependency-injection-registration-generation).