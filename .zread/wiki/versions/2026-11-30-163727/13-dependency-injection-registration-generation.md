Every generated GraphQL slice ends with a single Dart file that turns schema types into container entries. `DiGenerator` produces that file: a `configureGraphqlDi()` function that registers the shared `GraphQLClient`, then a datasource/repository pair for each object type reachable from the query root. This page documents how the registration list is derived from the schema, how the code is emitted with `code_builder`, which naming and scope rules apply, and what you must supply for the generated file to compile. Lifecycle semantics of the client itself live in [Lazy Client Lifecycle and Dependency Injection Provider](7-lazy-client-lifecycle-and-dependency-injection-provider); the pipeline that calls this generator is covered in [The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline).

Sources: [di_generator.dart](lib/src/di_generator.dart#L1-L15), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L87-L111)

## Position in the Generation Pipeline

DI generation is the fifth and final step of `SliceOrchestrator.generateAll()`, after entities, DTOs, and unions. The orchestrator collects registrations, instantiates a bare `DiGenerator`, and writes exactly one file at the output root — `graphql_di.dart` — rather than one file per type. Everything else in the pipeline emits per-type files into subdirectories, so the DI module is the single aggregation point of the slice.

```mermaid
flowchart LR
    A["GraphQLSchema"] --> B["_generateEntities()"]
    A --> C["_generateDtos()"]
    A --> D["_generateUnions()"]
    A --> E["_generateDiRegistrations()"]
    E -->|"List&lt;DiRegistration&gt;"| F["DiGenerator.generate()"]
    F --> G["graphql_di.dart"]
    H["datasources/&lt;snake&gt;_datasource.dart"] -.->|"import"| G
    I["repositories/&lt;snake&gt;_repository.dart"] -.->|"import"| G
```

Note the dashed edges: the generator emits `import` directives pointing at `datasources/` and `repositories/` files that `generateAll()` itself never writes. The datasource step in the orchestrator exists only as a comment about grouping operations by domain area, so those two directories are a seam you fill — see [Working With the Seam](#working-with-the-datasourcesrepositories-seam) below.

Sources: [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L32-L48), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L87-L110), [di_generator.dart](lib/src/di_generator.dart#L24-L33)

## From Query Root to Registration List

The generator's input is a `List<DiRegistration>`, and the orchestrator builds that list by walking the schema's query type. For each field on the query root it unwraps `field.type.innerType` — stripping `NonNull` and list wrappers — and keeps the field only if the result is a `GraphQLObjectType`. A `seen` set keyed on the type name deduplicates, so a `Product` returned by both `product(id:)` and `featuredProducts()` yields one registration. The default scope is `DiScope.singleton`, and the orchestrator never overrides it.

| Query-root field shape | Registered? | Reason |
| --- | --- | --- |
| `product(id: ID!): Product!` | Yes, `$Product` | `innerType` is a `GraphQLObjectType` |
| `products: [Product!]!` | Yes, once | list wrapper stripped by `innerType`; deduplicated by name |
| `search: SearchResult!` (union) | No | `innerType` is a `GraphQLUnionType` |
| `status: OrderStatus!` (enum) | No | not an object type |
| `count: Int!` (scalar) | No | not an object type |
| `__schema: __Schema!` | No | name starts with `__` |

The consequence is precise: **registration is driven by what the query root returns, not by how many types the schema declares**. An entity type that is only ever nested inside another entity gets no datasource and no repository, because no query field surfaces it directly.

Sources: [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L91-L106), [di_generator.dart](lib/src/di_generator.dart#L145-L153)

## Anatomy of the Emitted File

`DiGenerator.generate` builds a `cb.Library` with three kinds of directives and one method body. The two package imports are unconditional — `package:zuraffa/zuraffa.dart` for `ZuraffaContainer` and `package:graphql_plus/graphql_plus.dart` for `GraphQLClient` — while the relative imports are added per registration. Unlike the datasource generator, the DI module's `graphql_plus` import carries **no `show` clause**, so the whole fork surface is in scope. That the import names the fork rather than stock `graphql` is asserted by a golden test, which is how the fork constraint is enforced at the generation layer.

```dart
// Shape of the emitted graphql_di.dart (abridged)
import 'package:zuraffa/zuraffa.dart';
import 'package:graphql_plus/graphql_plus.dart';
import 'datasources/product_datasource.dart';
import 'repositories/product_repository.dart';

void configureGraphqlDi() {
  ZuraffaContainer.instance.registerSingleton<GraphQLClient>(
    () => GraphQLClientProvider.instance.client,
  );
  ZuraffaContainer.instance.registerSingleton<$ProductDatasource>(
    () => $ProductDatasource(
      ZuraffaContainer.instance.resolve<GraphQLClient>(),
    ),
  );
  ZuraffaContainer.instance.registerSingleton<ProductRepository>(
    () => ProductRepositoryImpl(
      ZuraffaContainer.instance.resolve<$ProductDatasource>(),
    ),
  );
}
```

Two `code_builder` idioms carry the whole file. First, each factory is a `cb.Method(...).closure`, which emits an arrow closure `() => expr` — this is what defers `GraphQLClientProvider.instance.client` from registration time to resolution time. Second, the container's generic type argument is passed as a positional type list (`[cb.refer('GraphQLClient')]`), so the type key and the constructed type always agree. The single generated method is named `configureGraphqlDi` and returns `void`.

Sources: [di_generator.dart](lib/src/di_generator.dart#L17-L59), [di_generator.dart](lib/src/di_generator.dart#L118-L127), [datasource_generator.dart](lib/src/datasource_generator.dart#L79-L98), [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L76-L89)

## The Three-Registration Resolution Chain

The client registration is emitted once, before the loop, and is hard-coded to `registerSingleton`. Inside the loop, each `DiRegistration` produces two more registrations: the datasource keyed on `$<Name>Datasource` and constructed with a resolved `GraphQLClient`, and the repository keyed on `<Name>Repository` but constructed from `<Name>RepositoryImpl` with a resolved datasource. The chain is container-mediated end to end, and no generated class ever touches `GraphQLClientProvider` — only the client factory closure does.

```mermaid
sequenceDiagram
    participant App
    participant C as ZuraffaContainer
    participant P as GraphQLClientProvider
    participant R as ProductRepositoryImpl
    participant D as $ProductDatasource
    App->>C: configureGraphqlDi()
    C-->>C: registerSingleton<GraphQLClient>(closure)
    C-->>C: registerSingleton<$ProductDatasource>(closure)
    C-->>C: registerSingleton<ProductRepository>(closure)
    App->>C: resolve<ProductRepository>()
    C->>R: ProductRepositoryImpl(datasource)
    R->>C: resolve<$ProductDatasource>()
    C->>D: $ProductDatasource(client)
    D->>C: resolve<GraphQLClient>()
    C->>P: instance.client (first access builds)
    P-->>C: GraphQLClient
```

| Registration | Type key | Factory body | Scope source |
| --- | --- | --- | --- |
| Client | `GraphQLClient` | `GraphQLClientProvider.instance.client` | always `registerSingleton` |
| Datasource | `$<Name>Datasource` | `$<Name>Datasource(resolve<GraphQLClient>())` | `DiRegistration.scope` |
| Repository | `<Name>Repository` | `<Name>RepositoryImpl(resolve<$<Name>Datasource>())` | `DiRegistration.scope` |

Because every factory is a closure, the whole graph is lazy: registration allocates nothing, and the first `resolve` triggers client construction through the provider's memoized getter.

Sources: [di_generator.dart](lib/src/di_generator.dart#L35-L112), [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L34-L48)

## Scope Semantics: Singleton vs Transient

`DiScope` has exactly two values, and the choice maps to a method name rather than a configuration object: `transient` selects `registerTransient`, anything else selects `registerSingleton`. The asymmetry with the client registration is deliberate and safe — a transient datasource still receives the one memoized client, so the WebSocket link is never duplicated per resolution. In practice the orchestrator always emits singletons, so `DiScope.transient` is reachable only when you call `DiGenerator` directly.

| Scope | Emitted call | Applies to | Reachable from `generateAll()` |
| --- | --- | --- | --- |
| `DiScope.singleton` (default) | `registerSingleton<T>(...)` | client, datasource, repository | Yes |
| `DiScope.transient` | `registerTransient<T>(...)` | datasource, repository only | No |

Sources: [di_generator.dart](lib/src/di_generator.dart#L61-L67), [di_generator.dart](lib/src/di_generator.dart#L152-L153), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L104-L104)

## Naming and Path Conventions

Type names flow into three namespaces unchanged, while file paths are derived through a private `_snakeCase`. Object types become entities named `$<Name>`, datasources `$<Name>Datasource` (matching the class the datasource generator emits), and repositories `<Name>Repository` / `<Name>RepositoryImpl`. The snake_case helper uses a two-branch regular expression — an underscore before an uppercase letter that follows a lowercase or digit, or before the last uppercase of a run — which handles acronym boundaries correctly.

| GraphQL type | Import path | Datasource key | Repository key |
| --- | --- | --- | --- |
| `Product` | `datasources/product_datasource.dart` | `$ProductDatasource` | `ProductRepository` |
| `ProductID` | `datasources/product_id_datasource.dart` | `$ProductIDDatasource` | `ProductIDRepository` |
| `SKU` | `datasources/sku_datasource.dart` | `$SKUDatasource` | `SKURepository` |
| `HTTPRequest` | `datasources/http_request_datasource.dart` | `$HTTPRequestDatasource` | `HTTPRequestRepository` |

One structural observation worth flagging: this `_snakeCase` is a byte-for-byte duplicate of the one in `SliceOrchestrator`, and neither uses `NamingUtils` — that utility exists but targets GraphQL document file names, a different problem. The duplication is harmless today because both copies must agree for the DI imports to resolve, but it is an implicit coupling rather than an enforced one.

Sources: [di_generator.dart](lib/src/di_generator.dart#L24-L33), [di_generator.dart](lib/src/di_generator.dart#L62-L64), [di_generator.dart](lib/src/di_generator.dart#L129-L142), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L123-L136), [naming_utils.dart](lib/src/gql/naming_utils.dart#L16-L43), [datasource_generator.dart](lib/src/datasource_generator.dart#L56-L56)

## Formatting, Failure Tolerance, and Write Policy

Emission follows a consistent two-stage pattern across the generators: `cb.DartEmitter` produces raw code, then `DartFormatter` normalizes it inside a `try`/`catch` on `FormatterException`, falling back to the unformatted string. The comment states the intent plainly — unformatted code is better than a crash — so a formatter edge case degrades readability instead of failing the run. The formatter is a `static final` instance, reused across calls.

The write policy sits one level up. `SliceOrchestrator._writeFile` skips any existing file unless `force` is true, and the CLI wires `force` to the `--force` flag, which also controls schema cache refresh. Regenerating `graphql_di.dart` into an existing output directory therefore requires `--force`; without it the file is silently left untouched and still counted as a generated path.

Sources: [di_generator.dart](lib/src/di_generator.dart#L13-L15), [di_generator.dart](lib/src/di_generator.dart#L118-L127), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L113-L121), [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L44-L58), [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L94-L99)

## Verification: What the Golden Tests Pin

Two tests cover this generator, at two different altitudes. The unit-level golden test calls `DiGenerator.generate` directly with a single `DiRegistration(name: 'Product')` and asserts the presence of `configureGraphqlDi`, `GraphQLClientProvider`, `GraphQLClient`, `ZuraffaContainer.instance`, and the exact fork import string. The pipeline-level golden test runs `generateAll()` into a temp directory and asserts that `graphql_di.dart` exists and contains `configureGraphqlDi` and `ZuraffaContainer`.

| Assertion | Level | Guard |
| --- | --- | --- |
| `configureGraphqlDi` present | both | entry-point contract |
| `ZuraffaContainer.instance` present | both | container wiring |
| `GraphQLClientProvider` + `GraphQLClient` present | unit | lazy client bridge |
| `import 'package:graphql_plus/graphql_plus.dart'` exact | unit | fork enforcement |
| file written at output root | pipeline | layout contract |

Neither test compiles the output, which is consistent with the seam: the `datasources/` and `repositories/` imports are expected to be unresolved until you add those directories.

Sources: [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L76-L89), [golden_test.dart](test/golden_test.dart#L125-L131)

## Working With the datasources/repositories Seam

To make the generated module compile, each registration needs a matching pair on disk: `datasources/<snake>_datasource.dart` exporting `$<Name>Datasource` with a positional `GraphQLClient` parameter, and `repositories/<snake>_repository.dart` exporting both `<Name>Repository` and `<Name>RepositoryImpl` with a positional datasource parameter. The datasource generator already emits the `$<Name>Datasource` class with exactly that constructor shape, so the datasource half is a matter of running it per domain; the repository half has no generator in this package and is yours to write or generate elsewhere.

| Symptom | Cause | Resolution |
| --- | --- | --- |
| Analyzer errors on `datasources/...` imports | datasource files not generated yet | generate them per domain, see [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods) |
| Analyzer errors on `repositories/...` imports | no repository generator in this package | supply `<Name>Repository` + `<Name>RepositoryImpl` |
| `StateError: GraphQLClientProvider not initialized` at first resolve | `initialize(config)` never ran | call it before `configureGraphqlDi()`, see [Configuring Client Endpoints, Headers, and Application Initialization](5-configuring-client-endpoints-headers-and-application-initialization) |
| `graphql_di.dart` unchanged after regeneration | `force` disabled | rerun with `--force` |
| An entity type has no registration | no query-root field returns it | expected; registration follows the query root |
| `$<Name>Datasource` missing for a query field | field returns a union, enum, or scalar | expected; only object types register |

Sources: [di_generator.dart](lib/src/di_generator.dart#L24-L33), [di_generator.dart](lib/src/di_generator.dart#L76-L111), [datasource_generator.dart](lib/src/datasource_generator.dart#L100-L129), [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L35-L41), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L113-L121)

## Where to Go Next

For how `TypeMapper` and the identifier rules shape the rest of the emitted slice, continue to [Schema Type Mapping and Identifier Naming Conventions](14-schema-type-mapping-and-identifier-naming-conventions). For the operational methods your datasources expose behind these registrations, see [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods), and for the client lifecycle that the first registration defers to, see [Lazy Client Lifecycle and Dependency Injection Provider](7-lazy-client-lifecycle-and-dependency-injection-provider). To see the surrounding five-step sequence and output tree, return to [The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline).