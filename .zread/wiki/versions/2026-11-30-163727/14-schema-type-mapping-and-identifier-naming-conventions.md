Every GraphQL schema is expressed in a type system that does not natively exist in Dart: nullable-by-default scalars, `NON_NULL` and `LIST` wrappers, enums, unions, and interfaces. Turning that schema into compiling, idiomatic Dart requires two distinct but tightly coupled disciplines — **type mapping** (GraphQL type → Dart type string) and **identifier naming** (GraphQL name → valid, collision-free Dart identifier). This page documents the exact rules the `zuraffa_graphql` generator applies, where those rules live, and how the local generators consume them. The material is scoped to mapping and naming only; the surrounding pipeline, datasource method bodies, and union error dispatch are covered on their own pages.

Sources: [zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L9-L20), [datasource_generator.dart](lib/src/datasource_generator.dart#L1-L28)

## The Two-Layer Mapping Architecture

Type mapping and naming are deliberately separated into two layers so that the same rules apply uniformly whether the generator is emitting an entity, a DTO, a datasource method signature, or a parsed document constant. The lower layer is the **`TypeMapper`** (owned by the `zuraffa` dependency), which converts a `GraphQLType` instance into a Dart type string and exposes static naming helpers. The upper layer is a thin set of local helpers in `zuraffa_graphql` that adapt those primitives to the specific artifacts this package emits — most importantly `zorphyType`, which upgrades bare object names to the `$`-prefixed generated class names, and `NamingUtils.documentVarName`, which produces document constant identifiers.

```mermaid
graph TD
    subgraph Z["zuraffa dependency (mapping core)"]
        GM["GraphQLType hierarchy<br/>Scalar / Object / Input / Enum / Union / Interface / List / NonNull"]
        TM["TypeMapper.mapType()<br/>GraphQLType → Dart type string"]
        DN["DartTypeNamer<br/>fieldName / className / reserved-word escapes"]
        ZT["zorphyType()<br/>adds $ / $$ prefixes"]
        GM --> TM
        TM --> DN
        TM --> ZT
    end
    subgraph L["zuraffa_graphql (local adapters)"]
        NU["NamingUtils.documentVarName()<br/>file name → camelCase var"]
        DG["DatasourceGenerator<br/>method + parameter names"]
        SO["SliceOrchestrator._snakeCase()<br/>type name → file name"]
        DD["DocumentsDartGenerator<br/>var + 'Document' suffix"]
    end
    TM --> DG
    ZT --> DG
    DN --> DG
    NU --> DD
    NU --> DG
    DN --> SO
```

The key architectural insight is that **`TypeMapper` is the single source of truth for type strings**, while `DartTypeNamer` is the single source of truth for identifier casing and reserved-word safety. Local code never re-implements scalar mapping or casing rules; it composes these primitives. The orchestrator instantiates a single `TypeMapper` (defaulting to `TypeMapper()` when none is supplied) and threads it through every generator so that a scalar override configured once applies everywhere.

Sources: [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L15-L26), [datasource_generator.dart](lib/src/datasource_generator.dart#L20-L28)

## The GraphQL Type Model

Before mapping can be understood, the shape of the input must be precise. Every schema type is an instance of the `GraphQLType` base class, which carries a `name`, a `kind`, and three structural getters: `isNonNull`, `isList`, and `innerType`. Named types (scalar, object, input, enum, union, interface) are leaves that report their own name. Two wrapper types — `GraphQLListType` and `GraphQLNonNullType` — delegate `innerType` down to the underlying named type, which is why `type.innerType` always yields the concrete named type regardless of how deeply it is wrapped. This unwrapping behavior is what lets the generators branch on "is this a union/list/object" without manually peeling wrappers.

| Type class | `kind` | `isList` | `isNonNull` | `innerType` resolves to |
|---|---|---|---|---|
| `GraphQLScalarType` | `scalar` | false | false | itself |
| `GraphQLObjectType` | `object` | false | false | itself |
| `GraphQLInputObjectType` | `inputObject` | false | false | itself |
| `GraphQLEnumType` | `enum$` | false | false | itself |
| `GraphQLUnionType` | `union` | false | false | itself |
| `GraphQLInterfaceType` | `interface` | false | false | itself |
| `GraphQLListType` | `list` | true | false | element's `innerType` |
| `GraphQLNonNullType` | `nonNull` | false | true | inner's `innerType` |

Sources: [graphql_type.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/types/graphql_type.dart#L3-L24), [graphql_type.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/types/graphql_type.dart#L127-L172)

## Type Mapping: `mapType` and the Nullability Rules

`TypeMapper.mapType` is a recursive function that walks the wrapper chain and emits a Dart type string. Its behavior is governed by three rules that together reproduce GraphQL's nullability semantics in Dart. First, a top-level `GraphQLNonNullType` strips the nullable marker by delegating to an internal non-null path. Second, a `GraphQLListType` maps to `List<T>` where `T` is the recursively mapped element type — element nullability is preserved because the element's own wrapper (or lack of one) is honored. Third, any bare named type is **nullable by default**, so it is suffixed with `?`. The net effect is that GraphQL's "everything is nullable unless marked `!`" convention becomes Dart's "everything is nullable unless wrapped in `NonNull`."

```mermaid
flowchart TD
    A["mapType(type)"] --> B{"is NonNull?"}
    B -->|yes| C["_mapNonNull(inner)<br/>no trailing ?"]
    B -->|no| D{"is List?"}
    D -->|yes| E["List< mapType(element) >"]
    D -->|no| F["namedBase(type) + '?'"]
    C --> D
    E --> A
    F --> G{"named type kind"}
    G -->|scalar| H["_mapScalarName"]
    G -->|enum/object/input/union/interface| I["type.name"]
    G -->|unknown| J["dynamic"]
```

The following table traces representative GraphQL types through `mapType` to their Dart equivalents. Note that a bare list keeps a non-null `List` (the list's own nullability is conveyed by an outer `NonNull` wrapper), while its elements retain their individual nullability.

| GraphQL type | Dart type | Reason |
|---|---|---|
| `String` | `String?` | named scalar, nullable by default |
| `String!` | `String` | `NonNull` strips `?` |
| `[String]` | `List<String?>` | list of nullable elements |
| `[String]!` | `List<String?>` | non-null list, elements still nullable |
| `[String!]!` | `List<String>` | non-null list of non-null elements |
| `Product` | `Product?` | named object, nullable by default |
| `Product!` | `Product` | non-null object |
| `[Product!]!` | `List<Product>` | non-null list of non-null objects |

Sources: [type_mapper.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/mapping/type_mapper.dart#L69-L108), [golden_test.dart](test/golden_test.dart#L133-L165)

## Scalar Mapping and Custom Scalar Overrides

Scalar resolution is a layered lookup that runs inside `_mapScalarName`. The order of precedence is deliberate and must be respected when reasoning about output: a **custom scalar override** from `.zfa.json` wins first, then the **built-in scalar table**, and finally an **unknown-scalar fallback** of `String`. The built-in table maps `String` and `ID` to `String`, `Int` to `int`, `Float` to `double`, `Boolean` to `bool`, and — as a spec-037 addition — `DateTime` to `DateTime`. The custom map is built by `TypeMapper.fromZfaConfig`, which reads `graphql.scalarMap` and throws a `FormatException` on any malformed entry rather than silently falling back, ensuring configuration errors surface loudly at generation time.

| GraphQL scalar | Dart type | Source of decision |
|---|---|---|
| `ID` | `String` | built-in table |
| `String` | `String` | built-in table |
| `Int` | `int` | built-in table |
| `Float` | `double` | built-in table |
| `Boolean` | `bool` | built-in table |
| `DateTime` | `DateTime` | built-in table (spec 037 FR-005) |
| `DateTime` (overridden) | e.g. `String` | `graphql.scalarMap` override wins |
| `URL` (custom, unmapped) | `String` | unknown-scalar fallback |

Sources: [type_mapper.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/mapping/type_mapper.dart#L28-L55), [type_mapper.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/mapping/type_mapper.dart#L139-L153)

## Named Types and the Zorphy `$` Prefix Upgrade

`TypeMapper.mapType` returns **bare** names for object and input types — a field of type `Product` maps to `Product?`, not `$Product?`. The generated code, however, emits entity and DTO classes whose names are prefixed with `$` (for example `$Product`, `$ProductListOptions`). The bridge between these two facts is the `zorphyType` helper, which post-processes the mapped string: if the underlying named type is an object or input, it rewrites the bare name to `$Name`; if it is a union, it rewrites to the sealed base name `$$Name`. Scalars, enums, lists, and nullability markers pass through untouched. This is why datasource method signatures reference `$Product` and `$$AddItemToOrderResult` while the raw `mapType` output stays bare.

| Underlying named type | `mapType` output | `zorphyType` output |
|---|---|---|
| Object `Product` | `Product?` | `$Product?` |
| Input `ProductListOptions` | `ProductListOptions?` | `$ProductListOptions?` |
| Union `AddItemToOrderResult` | `AddItemToOrderResult?` | `$$AddItemToOrderResult?` |
| Enum `CurrencyCode` | `CurrencyCode?` | `CurrencyCode?` (unchanged) |
| Scalar `Int` | `int?` | `int?` (unchanged) |

The `$` and `$$` prefixes are not cosmetic: they are the naming contract that lets the generator distinguish a generated wrapper class (`$Product`) from a sealed union base (`$$AddItemToOrderResult`) and from a plain enum, all within the same type-string algebra. The golden tests assert these exact prefixes, confirming they are load-bearing identifiers rather than incidental formatting.

Sources: [codegen_types.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/codegen/codegen_types.dart#L3-L21), [datasource_generator.dart](lib/src/datasource_generator.dart#L183-L201), [track_3_4_golden_test.dart](test/track_3_4_golden_test.dart#L152-L168)

## Identifier Naming Conventions and Reserved-Word Escapes

Identifier safety is handled by `DartTypeNamer`, which enforces two casing conventions and two documented escape strategies. Field and variable names are rendered as **camelCase**; class and type names are rendered as **PascalCase**. When a camelCase field name collides with a Dart keyword or built-in type identifier (for example `class`, `int`, `list`), it is prefixed with `_$` to produce valid, non-colliding Dart such as `_$class`. When a PascalCase class name collides with a built-in Dart type name (for example `String`, `List`, `Object`), it is suffixed with `$` to produce `String$` or `List$`. Both escapes are intentionally unusual-looking so that a generated collision is visually obvious in the output.

```mermaid
graph LR
    A["GraphQL name"] --> B{"target kind"}
    B -->|field / variable| C["_toCamelCase"]
    B -->|class / type| D["_toPascalCase"]
    C --> E{"reserved field word?"}
    E -->|yes| F["'_$' + camel<br/>class → _$class"]
    E -->|no| G["camel"]
    D --> H{"reserved class word?"}
    H -->|yes| I["pascal + '$'<br/>String → String$"]
    H -->|no| J["pascal"]
```

Casing conversion itself is segment-based: the input is split on any run of non-alphanumeric characters, empty segments are dropped, and the segments are re-joined with either lower-first (camelCase) or upper-first (PascalCase) casing. Acronym segments are normalized — an all-caps segment like `SKU` lowercases entirely to `sku` in camelCase, and a mid-name acronym like `ORDER` normalizes to `Order` in PascalCase — which keeps generated identifiers predictable regardless of the source casing style.

| GraphQL name | Convention | Dart identifier | Escape applied |
|---|---|---|---|
| `description` | field | `description` | none |
| `productVariantId` | field | `productVariantId` | none |
| `class` | field | `_$class` | `_$` prefix (keyword) |
| `int` | field | `_$int` | `_$` prefix (built-in type) |
| `Product` | class | `Product` | none |
| `String` | class | `String$` | `$` suffix (built-in type) |
| `List` | class | `List$` | `$` suffix (built-in type) |

Sources: [dart_type_namer.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/mapping/dart_type_namer.dart#L18-L123), [type_mapper.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/mapping/type_mapper.dart#L199-L207)

## Enum Value Naming

Enum values follow a distinct rule from fields and classes because GraphQL enums are conventionally `SCREAMING_SNAKE_CASE` while Dart enum constants are camelCase. `TypeMapper.enumValue` lowercases the whole value, splits on `_`, and re-joins with upper-first casing on every segment after the first — so `IN_PROGRESS` becomes `inProgress` and a single-word value like `ACTIVE` becomes `active`. This conversion is applied wherever enum values are emitted, keeping the generated Dart enum surface idiomatic while the wire format stays in the original screaming form for JSON serialization.

| GraphQL enum value | Dart enum constant |
|---|---|
| `ACTIVE` | `active` |
| `IN_PROGRESS` | `inProgress` |
| `OUT_OF_STOCK` | `outOfStock` |

Sources: [type_mapper.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/graphql/mapping/type_mapper.dart#L209-L220)

## Document Variable Naming and Collision Detection

Parsed GraphQL documents are emitted as `DocumentNode` constants whose names are derived from the `.graphql` file name. `NamingUtils.documentVarName` performs this conversion deterministically: it strips a trailing `.graphql` extension, replaces every non-alphanumeric character with `_`, splits on `_`, and applies the same lower-first / upper-first casing used elsewhere. The transformation is intentionally **deterministic** so that the documents generator can detect collisions — two files in different directories that reduce to the same camelCase stem would otherwise silently overwrite each other. When a collision is detected, generation fails with a `StateError` naming the offending file, forcing a rename rather than emitting broken code.

| Input file name | `documentVarName` | Emitted constant |
|---|---|---|
| `get_todo.graphql` | `getTodo` | `getTodoDocument` |
| `user-by-id.graphql` | `userById` | `userByIdDocument` |
| `GetTodo.graphql` | `getTodo` | `getTodoDocument` |
| `all products.graphql` | `allProducts` | `allProductsDocument` |
| `___` (separators only) | `''` | (empty stem) |

The `Document` suffix is appended by the consumers, not by `documentVarName` itself: the documents generator forms `'${documentVarName(fileName)}Document'`, and the datasource generator forms the same suffix through its private `_documentVarName` helper so that method bodies reference the exact constant the documents file declares.

Sources: [naming_utils.dart](lib/src/gql/naming_utils.dart#L44-L74), [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L47-L61), [datasource_generator.dart](lib/src/datasource_generator.dart#L572-L574), [naming_utils_test.dart](test/naming_utils_test.dart#L5-L67)

## File Naming and Method Naming

Two further naming rules operate at the artifact level. File names for generated entities, DTOs, and unions are produced by `SliceOrchestrator._snakeCase`, which converts a PascalCase type name to `snake_case` while correctly handling acronym boundaries — `ProductID` becomes `product_id`, `SKU` becomes `sku`, and `HTTPRequest` becomes `http_request` — so that file paths stay stable and readable. Method names on generated datasources are produced by two small local helpers: `_camelCase` lowercases only the first character of the GraphQL field name (preserving internal casing), while `_pascalCase` uppercases only the first character and is used to build the `watch` + PascalCase field form for subscription watch methods such as `watchProductUpdated`.

| Artifact | Source name | Naming rule | Result |
|---|---|---|---|
| Entity file | `ProductID` | `_snakeCase` (acronym-aware) | `product_id.dart` |
| Entity file | `HTTPRequest` | `_snakeCase` | `http_request.dart` |
| Query method | `productUpdated` | `_camelCase` | `productUpdated` |
| Watch method | `productUpdated` | `watch` + `_pascalCase` | `watchProductUpdated` |
| Document constant | `get_todo` | `documentVarName` + `Document` | `getTodoDocument` |

Sources: [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L50-L85), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L123-L136), [datasource_generator.dart](lib/src/datasource_generator.dart#L495-L498), [datasource_generator.dart](lib/src/datasource_generator.dart#L576-L582)

## End-to-End: From Schema Field to Generated Signature

The following interaction diagram traces a single non-null object field through every mapping and naming layer, showing how the two disciplines compose to produce one line of generated Dart. A field `product` returning `Product!` with an argument `id: ID!` becomes a method returning `Future<SignalResult<$Product>>` whose parameter is `String id` and whose document constant is `productDocument`.

```mermaid
sequenceDiagram
    participant Schema as GraphQLSchema
    participant TM as TypeMapper
    participant ZT as zorphyType
    participant DN as DartTypeNamer
    participant NU as NamingUtils
    participant DG as DatasourceGenerator
    Schema->>TM: mapType(Product!) 
    TM-->>ZT: "Product" (bare, non-null)
    ZT-->>DG: "$Product" (zorphy upgrade)
    Schema->>DN: fieldName("id") / mapType(ID!)
    DN-->>DG: "id" / "String"
    DG->>NU: documentVarName("product") + "Document"
    NU-->>DG: "productDocument"
    DG-->>Schema: Future<SignalResult<$Product>> product({required String id})
```

This composition is the reason the codebase can guarantee consistency: because every generator routes through the same `TypeMapper` and `DartTypeNamer`, a scalar override, a reserved-word escape, or a nullability decision made once is reflected identically across entities, DTOs, datasources, and document constants. There is no per-generator re-derivation of casing or scalar rules to drift out of sync.

Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L183-L217), [golden_test.dart](test/golden_test.dart#L99-L114)

## Where to Go Next

Having established how types and identifiers are mapped and named, the natural next steps are the pages that consume these conventions in depth. To see how the mapped return types and named methods are assembled into full remote datasource classes with `SignalResult` wrapping, read [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods). To understand how union types (mapped to `$$Name` sealed bases) are dispatched on `__typename` and folded into structured errors, continue to [Sealed Union Mapping and Structured Error Dispatch](12-sealed-union-mapping-and-structured-error-dispatch). For the broader orchestration that ties entities, DTOs, unions, and DI together, see [The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline). And for how the generated `DocumentNode` constants are compiled and deduplicated, proceed to [Compiling DocumentNode Constants and Duplicate Detection](18-compiling-documentnode-constants-and-duplicate-detection).