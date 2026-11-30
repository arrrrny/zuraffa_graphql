`GraphQLValidator` is the semantic gate of the `zuraffa_graphql` toolchain: it takes a `gql` AST document plus the cached `GraphQLSchema` and returns a list of structured `ValidationError` objects describing everything that does not line up with the schema. It is the only component in the package that reasons about *meaning* rather than syntax — every other generator either produces AST nodes or serializes them. This page explains what the validator checks, how variable types are verified against argument types through canonical string normalization, how errors are modeled and consumed, and where the current implementation's boundaries lie.

Sources: [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L1-L39), [zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L20-L20)

## Where Validation Sits in the Pipeline

Validation is a pure, side-effect-free pass over an already-built document. The **AST-Based GraphQL Document Construction** layer builds documents from schema metadata, the validator inspects them, and the preservation layer decides whether an existing `.graphql` file may be kept. Because the validator neither mutates the document nor throws on its own, callers choose the enforcement policy: the golden test treats a non-empty error-severity list as failure, while `GqlFilePreserver` treats it as a signal to overwrite.

```mermaid
flowchart LR
    S["GraphQLSchema<br/>(cached / parsed)"] --> B["GraphQLDocumentBuilder<br/>buildQueryDocument()"]
    B --> D["ast.DocumentNode"]
    D --> V["GraphQLValidator.validate()"]
    S --> V
    V --> E["List&lt;ValidationError&gt;"]
    E --> P["GqlFilePreserver.decide()"]
    E --> T["Test assertion<br/>severity == error"]
    P --> A["preserve / overwrite / generate"]
```

The validator is exported from the package barrel alongside the builder and the preserver, so downstream code constructs it directly with the same schema instance used for generation. Its single dependency is the schema object; it holds no cache, no configuration, and no state between calls.

Sources: [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L17-L39), [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L49-L64), [track_3_5_golden_test.dart](test/track_3_5_golden_test.dart#L38-L44)

## The Validation Surface

`validate()` iterates `document.definitions` and dispatches each definition to a dedicated handler: operation definitions go to `_validateOperation`, fragment definitions to `_validateFragment`. Anything else in the definition list is ignored silently. Each handler returns a `List<ValidationError>` and the results are concatenated, so a single pass reports *all* problems found rather than stopping at the first one.

| Check | Where | Message shape | Severity |
| --- | --- | --- | --- |
| Root operation type exists | `_validateOperation` | `Schema has no {query\|mutation\|subscription} type defined` | error |
| Top-level field exists on root type | variable-usage scan | `Unknown field "X" on type Y` | error |
| Field exists on parent type | `_validateField` | `Unknown field "X" on type Y` | error |
| Selection on non-object type | `_validateField` | `Cannot select field "X" on non-object type Y` | error |
| Argument exists on schema field | `_validateOperation` | `Unknown argument "a" on field "f"` | error |
| Variable type matches argument type | `_validateOperation` | `Variable $v type T does not match argument a expected type E` | error |
| Variable declared but unused | `_validateOperation` | `Variable $v is defined but never used` | **warning** |
| Fragment type condition exists | `_validateFragment` | `Fragment type condition "T" does not exist in schema` | error |
| Fragment condition is object/interface | `_validateFragment` | `... is not an object or interface type` | error |

The root-type resolution is a `switch` over `op.type` mapping `OperationType.query`, `.mutation`, and `.subscription` onto `schema.getQueryType()`, `getMutationType()`, and `getSubscriptionType()`. When the schema declares no such root type, validation of that operation returns immediately with the single root-type error — no field or variable checks are attempted against a missing root.

Sources: [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L30-L59), [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L180-L198), [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L234-L263)

## Variable Type Verification by Canonical String Comparison

Variable verification is the most distinctive part of the validator. Rather than walking a type lattice or implementing GraphQL's full variable-usage rules, the implementation **normalizes both sides to a canonical type string and compares them for exact equality**. The AST side is rendered by `_astTypeToString`, which recurses through `ListTypeNode` and `NamedTypeNode` and appends `!` when `isNonNull` is set; the schema side is rendered by `_schemaTypeToString`, which recurses through `GraphQLNonNullType` and `GraphQLListType` and falls back to `type.innerType.name` for named types. Both produce the same grammar: `Name`, `Name!`, `[Name]`, `[Name]!`.

```mermaid
flowchart TD
    VD["op.variableDefinitions"] --> A1["_astTypeToString(varDef.type)"]
    A1 --> S1["varType<br/>e.g. ID!"]
    SEL["op.selectionSet.selections<br/>(top-level FieldNodes)"] --> ARG["field.arguments"]
    ARG --> U{"arg.value is<br/>VariableNode<br/>== varName?"}
    U -- no --> SEL
    U -- yes --> F["rootType.fields<br/>lookup by field name"]
    F --> FA["schemaField.args<br/>lookup by arg name"]
    FA --> S2["_schemaTypeToString(schemaArg.type)"]
    S2 --> C{"varType == expectedType?"}
    C -- no --> E1["ValidationError<br/>type mismatch"]
    C -- yes --> OK["no error"]
    U -- never matched --> W["ValidationError<br/>never used (warning)"]
```

Because the comparison is exact string equality, the check is simultaneously strict about **nullability** and **named type identity**: a `String` variable supplied to a `String!` argument fails, and an `ID` variable supplied to a `String` argument fails even though both map to the same Dart type downstream. Wrapper nesting is preserved, so `[[String]]` and `[String]!` are distinguishable. Default values are not part of the comparison — `defaultValue` is only present on the AST node to satisfy the `gql` printer and is never read by the validator.

| Schema argument type | Canonical string | Variable `$id: ID!` | Result |
| --- | --- | --- | --- |
| `GraphQLNonNullType(GraphQLScalarType('ID'))` | `ID!` | `ID!` | pass |
| `GraphQLScalarType('String')` | `String` | `String!` | mismatch |
| `GraphQLListType(GraphQLNonNullType(String))` | `[String!]` | `[String!]` | pass |
| `GraphQLNonNullType(GraphQLListType(String))` | `[String]!` | `[String]` | mismatch |

The builder produces exactly the mirror image of this normalization when it constructs variable definitions: `_buildTypeNode` and `_buildNullableTypeNode` emit `NamedTypeNode`/`ListTypeNode` with `isNonNull` set from the presence of a `GraphQLNonNullType` wrapper, which is why builder-generated documents round-trip through the validator without spurious mismatches.

Sources: [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L74-L145), [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L265-L286), [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L230-L264)

## Recursive Field Validation and Inline Type Resolution

Field validation is a depth-first recursion carrying a `path` of field names for error reporting. Before checking membership, `_validateField` unwraps the parent type through a `switch` covering `GraphQLObjectType`, `GraphQLNonNullType`, and `GraphQLListType`; if the parent is anything else the recursion stops with a non-object-type error. Field lookup uses `firstWhere` with an `orElse` that returns a sentinel `GraphQLField(name: '')`, and an empty sentinel name is the signal that the field does not exist — this avoids exceptions on the hot path and keeps the error construction in one place.

A subtlety worth internalizing is **inline type resolution**. Hand-built and test schemas frequently declare a field whose return type is an inline `GraphQLObjectType(name: 'Product', fields: [])` — an object type with no fields — while the schema's `types` map holds the fully populated `Product`. `_resolveObjectType` detects this case: it looks the type up by name in the schema and prefers the registered definition whenever that definition is an object type with a non-empty field list, falling back to the inline instance otherwise. Without this, every nested selection under such a field would be reported as unknown.

Recursion descends only into `FieldNode` sub-selections, using `schemaField.type.innerType` as the child's parent type — `innerType` strips both list and non-null wrappers, so lists of objects validate identically to single objects. `FragmentSpreadNode` sub-selections are explicitly skipped with a comment noting that fragments are validated separately, which is accurate at the definition level: `_validateFragment` confirms the type condition resolves to an existing schema type and that the type is an object or interface, but it does not validate the fragment's own field selections.

Sources: [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L150-L232), [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L200-L218), [graphql_validator_test.dart](test/graphql_validator_test.dart#L7-L47)

## Error Model and Consumption

Three small types make up the public error surface, all defined in the same file as the validator. `ValidationError` carries a human-readable `message`, an optional `location` string, an optional `path` of field names, and a `severity` defaulting to `ValidationSeverity.error`; its `toString()` renders as `[severity] location: message`. `ValidationSeverity` is a two-value enum, `error` and `warning`, and only `error` is treated as blocking by callers. `ValidationException` wraps a list of errors for callers that prefer fail-fast behavior — note that nothing inside this package throws it; it exists for consumer code, and the doc comment on the class shows the intended `if (errors.isNotEmpty) throw ValidationException(errors)` idiom.

Location extraction is deliberately best-effort: `_locationOf` reads `node.span?.start.line` and emits `line:N`, or `line:?` when the node has no source span. Nodes synthesized by `GraphQLDocumentBuilder` have no span, so generated documents produce `line:?` while parsed `.graphql` files — the path used by the preserver — produce real line numbers.

| Consumer | Policy | Outcome |
| --- | --- | --- |
| `GqlFilePreserver.decide` | any `error`-severity entry blocks preservation | `PreserverAction.overwrite` |
| `GqlFilePreserver.decide` | zero `error`-severity entries (warnings allowed) | `PreserverAction.preserve` |
| Golden / unit tests | zero `error`-severity entries expected | test failure otherwise |
| Consumer application code | caller-defined | `ValidationException` if desired |

Sources: [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L288-L323), [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L49-L64), [graphql_validator_test.dart](test/graphql_validator_test.dart#L58-L63)

## Known Boundaries of the Current Implementation

Precision about what the validator does *not* do is as important as the feature list, because these boundaries are observable in behavior and are covered by no compensating check elsewhere in the package.

The `operationName` parameter of `validate()` is accepted but never read; validation always covers every operation and fragment in the document, so passing a name has no filtering effect. The variable-usage scan inspects only top-level selections of the operation — a variable consumed inside a nested sub-selection or inside a fragment spread is not seen, and the variable is reported as an unused-variable *warning* (non-blocking, but noisy). Fragment spreads encountered during field recursion are skipped rather than expanded, and fragment definitions themselves receive only type-condition checks, not field-existence checks. Parent-type unwrapping in `_validateField` does not include `GraphQLInterfaceType`, so selecting fields on an interface-typed parent yields the non-object-type error even though interfaces are accepted as fragment type conditions. Finally, `path` is populated only by `_validateField`, so operation-level errors carry a location but no path.

Sources: [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L24-L39), [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L79-L145), [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L161-L166), [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L214-L216)

## Using the Validator Directly

The intended usage is three lines: construct with the schema, validate the document, filter or throw on the result. The pattern below mirrors both the class documentation and the existing test suite, and is the same shape the preserver uses internally.

```dart
final validator = GraphQLValidator(schema: schema);
final doc = GraphQLDocumentBuilder(schema: schema).buildQueryDocument(
  operationName: 'GetProduct',
  fieldName: 'product',
  fields: ['id', 'name'],
  args: {'id': GraphQLNonNullType(ofType: GraphQLScalarType(name: 'ID'))},
);

final errors = validator.validate(doc);
final blocking = errors.where((e) => e.severity == ValidationSeverity.error);
if (blocking.isNotEmpty) throw ValidationException(blocking.toList());
```

Two practical rules follow from the implementation. Build documents with `GraphQLDocumentBuilder` whenever possible, since its type-node construction is the exact inverse of the validator's string normalization and therefore cannot produce nullability mismatches. And when a validation error names an unknown field on a nested type, suspect an inline object type with an empty field list before suspecting the document — `_resolveObjectType` only recovers when the schema map holds a populated definition under the same name.

Sources: [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L12-L16), [graphql_validator_test.dart](test/graphql_validator_test.dart#L49-L90), [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L223-L232)

## Where to Go Next

Validation is best understood in the context of the layers on either side of it. Read [AST-Based GraphQL Document Construction](15-ast-based-graphql-document-construction) for how the documents the validator inspects are assembled from schema metadata, then [Non-Destructive Document Preservation and Unvalidated Fallbacks](17-non-destructive-document-preservation-and-unvalidated-fallbacks) for the policy that consumes validation results to decide whether a user's `.graphql` edits survive regeneration. For the duplicate-name and header-stripping behavior that runs after validation on the generated Dart side, continue to [Compiling DocumentNode Constants and Duplicate Detection](18-compiling-documentnode-constants-and-duplicate-detection).