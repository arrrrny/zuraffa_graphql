The `DatasourceGenerator` is the code-generation component that turns schema-derived operation descriptors into fully implemented Dart remote datasource classes. Every generated method speaks one uniform contract: it accepts typed arguments, dispatches a document against a `graphql_plus` client, and returns a `SignalResult<T>` that carries either a parsed entity or a structured `AppFailure`. This page dissects how that contract is emitted — the class scaffold, the query/mutation bodies, the synchronous subscription/watch variants, and the `SignalResult` failure taxonomy — while linking out to the runtime and union machinery that surround it. Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L7-L47)

## Architectural Position in the Generation Pipeline

The generator sits downstream of schema parsing and document compilation. It consumes plain configuration objects (`QueryConfig`, `MutationConfig`, `SubscriptionConfig`) — each carrying a `fieldName`, a `GraphQLType` return type, typed `args`, and a `document` reference — and emits a single class named `$<Name>Datasource`. It does not read files or the schema itself; that separation is what makes it deterministic and unit-testable in isolation. The class it produces imports the `graphql_plus` client surface, the Zuraffa result types, and (conditionally) a generated `documents.dart` holding `DocumentNode` constants.

```mermaid
flowchart TD
    A[QueryConfig / MutationConfig / SubscriptionConfig] --> B[DatasourceGenerator.generate]
    B --> C{Operation kind}
    C -->|query| D[_buildQueryMethod]
    C -->|mutation| E[_buildMutationMethod]
    C -->|subscription| F[_buildSubscriptionMethod]
    C -->|watch enabled| G[_buildWatchMethod]
    C -->|watch disabled| H[_buildWatchStub]
    D --> I[Future SignalResult T]
    E --> I
    F --> J[SignalResult T via subscribeTo]
    G --> J
    H --> K[SignalResult T failure stub]
    I --> L[DartEmitter + DartFormatter]
    J --> L
    K --> L
    L --> M[$NameDatasource class]
```

The `generate` method first computes two booleans that gate the emitted surface: `hasUnionOperation` (whether any non-list query/mutation returns a `GraphQLUnionType`) and `hasDocumentReferences` (whether at least one method actually references a document constant). These flags decide whether the `_errorConfig` field and `_mapError` helper are emitted, and whether the `documents.dart` import is added. Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L49-L98)

## The Generator Contract

`DatasourceGenerator` is configured once and invoked per domain area. Its constructor exposes four knobs, each of which changes the shape of the emitted class.

| Parameter | Type | Effect on generated code |
|---|---|---|
| `typeMapper` | `TypeMapper` (required) | Maps GraphQL types to Dart type references and normalizes argument names via `TypeMapper.fieldName`. |
| `enableSubscriptions` | `bool` (default `false`) | When `true`, watch methods become live `subscribeTo` calls and subscription methods are emitted; when `false`, watch methods become failure stubs and subscriptions are skipped. |
| `errorConfig` | `ErrorMappingConfig?` | When set and a union operation exists, emits the `_errorConfig` field, a `_mapError` helper, and `__typename`-based dispatch. |
| `documentsImportPath` | `String` (default `graphql/documents.dart`) | Import path for the generated `DocumentNode` constants file; only added when a method references a document. |

The `documentsImportPath` is emitted verbatim as a Dart import, so it is resolved **relative to the generated datasource file's own directory** — with the default `graphql/documents.dart`, a datasource at `lib/graphql/datasources/product_datasource.dart` imports `lib/graphql/datasources/graphql/documents.dart`. The pages that show the documents output at `lib/graphql/documents.dart` therefore assume a `documentsImportPath` tuned to that layout (as `test/track_3_5_golden_test.dart` does); the default itself is only the literal string, not a guarantee about where the file lands.

The `generate` call itself takes the domain `name` plus four operation lists — `queries`, `mutations`, `subscriptions`, and `watches`. The class name is derived as `$<name>Datasource`, and a single `_client` field of type `GraphQLClient` is injected through a `toThis` constructor parameter. Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L20-L44), [datasource_generator.dart](lib/src/datasource_generator.dart#L100-L129)

## Query and Mutation Method Bodies

Query and mutation methods are structurally identical apart from the client call (`_client.query` vs `_client.mutate`) and are both emitted as `async` methods returning `Future<SignalResult<T>>`. The return type `T` is resolved by `zorphyType(typeMapper, returnType)`, and each GraphQL argument becomes a required positional parameter whose name is normalized through `TypeMapper.fieldName` and whose type comes from `typeMapper.mapType`. The body is assembled statement-by-statement as raw `cb.Code` blocks rather than composed from `code_builder` expression trees, giving the generator byte-level control over the emitted text. Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L183-L217), [datasource_generator.dart](lib/src/datasource_generator.dart#L284-L318)

The generated body follows a fixed five-phase template: build the options object with the document constant and a variables map keyed by the original GraphQL argument names; await the client call; short-circuit on `result.hasException` with a `NetworkFailure`; extract the payload from `result.data?[fieldName]`; and finally parse into an entity and return `SignalResult.success`. The list-vs-object distinction drives the extraction and mapping step. Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L206-L282)

```dart
// Emitted shape (object-returning query, abbreviated)
Future<SignalResult<$Product>> product(ID id) async {
  final result = await _client.query(QueryOptions(
    document: productDocument,
    variables: { 'id': id },
  ));
  if (result.hasException) {
    return SignalResult<$Product>.failure(
      NetworkFailure(result.exception.toString()),
    );
  }
  final data = result.data?['product'] as Map<String, dynamic>?;
  if (data == null) {
    return SignalResult<$Product>.failure(
      const ServerFailure('No data returned'),
    );
  }
  final entity = $Product.fromJson(data);
  return SignalResult<$Product>.success(entity);
}
```

For list-returning operations the generator instead casts to `List<dynamic>?`, maps each element through `$.<InnerType>.fromJson`, and returns the mapped list — the null guard still yields a `ServerFailure('No data returned')`. Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L231-L254), [datasource_generator.dart](lib/src/datasource_generator.dart#L331-L354)

### The SignalResult Failure Taxonomy

Every generated method funnels failures into a small, closed set of `AppFailure` variants. Understanding this taxonomy is essential for consuming the generated datasources, because callers branch on the failure subtype rather than parsing strings.

| Failure variant | Emitted when | Origin phase |
|---|---|---|
| `NetworkFailure` | `result.hasException` is true (transport/GraphQL errors, timeouts) | Client call |
| `ServerFailure('No data returned')` | `result.data?[field]` is `null` | Payload extraction |
| `ServerFailure('Missing __typename ...')` | Union result lacks `__typename` (no errorConfig path) | Union dispatch |
| `AppFailure.from(e, st)` | Subscription stream emits an error (runtime, not generator) | Resilient stream |

The success path is always `SignalResult<T>.success(entity)`. This closed taxonomy is what lets the layer above treat every remote call uniformly. Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L219-L278), [datasource_generator.dart](lib/src/datasource_generator.dart#L421-L439)

## Union-Returning Operations

When a non-list query or mutation returns a union, the generator branches into `_buildUnionHandler` instead of the plain object path. Two sub-modes exist. Without an `errorConfig`, the handler reads `__typename`, guards against its absence with a `ServerFailure`, and unwraps the sealed union class `$$<UnionName>.fromJson(data)` directly. With an `errorConfig`, it delegates to `UnionResultHandler.buildHandler`, which emits `__typename` dispatch that maps error variants to `AppFailure` via the baked-in `_errorConfig` and `_mapError` helper. The full dispatch and mapping semantics are covered in [Sealed Union Mapping and Structured Error Dispatch](12-sealed-union-mapping-and-structured-error-dispatch). Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L384-L454)

## Subscription and Watch Methods — Synchronous SignalResult

Subscriptions and watches break the `Future` pattern: they return a bare `SignalResult<T>` synchronously because the value is a live signal that updates on every event, not a one-shot future. Both delegate to the `subscribeTo<T>` extension on `GraphQLClient`, passing the document constant, a `parser` closure that calls `$.<InnerType>.fromJson(data[fieldName])`, and the variables map. The only structural difference between a subscription method and a live watch method is the method name — watches are prefixed with `watch` + PascalCase field name — and a leading comment on the watch variant. Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L456-L535)

When `enableSubscriptions` is `false`, watch methods are emitted as stubs by `_buildWatchStub`. The stub keeps the identical signature and argument list but its body prints a diagnostic and returns `SignalResult<T>.failure(const NetworkFailure('Subscriptions disabled'))`. This preserves the call-site contract so downstream code compiles unchanged whether or not a WebSocket endpoint is configured, and the golden tests assert that the stub never references `subscribeTo`. Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L148-L158), [datasource_generator.dart](lib/src/datasource_generator.dart#L537-L570), [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L49-L74)

| Aspect | Subscription method | Live watch method | Watch stub (disabled) |
|---|---|---|---|
| Return type | `SignalResult<T>` | `SignalResult<T>` | `SignalResult<T>` |
| Async? | No | No | No |
| Client call | `subscribeTo<T>` | `subscribeTo<T>` | none |
| Method name | `camelCase(field)` | `watchPascal(field)` | `watchPascal(field)` |
| Failure mode | — | — | `NetworkFailure('Subscriptions disabled')` |

The `subscribeTo` runtime that backs these methods — the `SubscriptionStream` resilient-retry wrapper and `StreamToSignalResultAdapter` — is a client-runtime concern documented separately in [Resilient Subscription Streams and SignalResult Adaptation](8-resilient-subscription-streams-and-signalresult-adaptation). Sources: [subscription_stream.dart](lib/src/client/subscription_stream.dart#L124-L139)

## Document Constant Resolution

Generated methods never inline `gql(r'''...''')` strings. Instead, each method references a document variable derived deterministically from the operation's field name: `NamingUtils.documentVarName(fieldName)` with a `Document` suffix appended, so `product` becomes `productDocument` and `addItemToOrder` becomes `addItemToOrderDocument`. This is the same naming function used by the `documents.dart` compiler, which guarantees the reference and the declaration agree. The `documents.dart` import is emitted only when `hasDocumentReferences` is true, so a class containing only disabled watch stubs does not carry a dangling import. The compilation of those constants is detailed in [Compiling DocumentNode Constants and Duplicate Detection](18-compiling-documentnode-constants-and-duplicate-detection). Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L71-L98), [datasource_generator.dart](lib/src/datasource_generator.dart#L572-L574), [naming_utils.dart](lib/src/gql/naming_utils.dart#L44-L74), [track_3_5_golden_test.dart](test/track_3_5_golden_test.dart#L103-L133)

## Emission and Formatting

The assembled `cb.Library` is rendered by a `DartEmitter` and then passed through `DartFormatter`. Formatting is best-effort: a `FormatterException` is swallowed and the unformatted-but-valid source is returned, ensuring a formatting quirk can never abort generation. The three imports wired into every class are `package:zuraffa/zuraffa.dart` (result/failure types and `zorphyType`), the `graphql_plus` client surface (`GraphQLClient`, `QueryOptions`, `MutationOptions`, `SubscriptionOptions`, `WatchQueryOptions`), and the conditional documents import. Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L79-L98), [datasource_generator.dart](lib/src/datasource_generator.dart#L172-L181)

## Where to Go Next

Having seen how the datasource surface and its `SignalResult` methods are generated, continue with [Sealed Union Mapping and Structured Error Dispatch](12-sealed-union-mapping-and-structured-error-dispatch) for the `__typename` dispatch internals, then [Dependency Injection Registration Generation](13-dependency-injection-registration-generation) to see how these datasources are wired into the container. For the runtime that makes the synchronous `SignalResult` from subscriptions resilient, read [Resilient Subscription Streams and SignalResult Adaptation](8-resilient-subscription-streams-and-signalresult-adaptation).