This page dissects the `GraphQLDocumentBuilder` — the component that turns schema metadata into real `.graphql` files by assembling typed `package:gql` AST nodes rather than concatenating strings. The scope is strictly the construction and serialization of document ASTs; validation, file preservation, and `documents.dart` compilation are covered on their own pages and referenced here only at the boundary.

## First Principles: Why an AST Instead of a String Template
The builder exists to eliminate the class of bugs that string interpolation invites — unbalanced braces, malformed variable declarations, and silently invalid documents that only surface at runtime. Its own documentation states the contract plainly: "No string templates — every document is built from typed AST nodes and serialized via `gql/language.dart` `printNode()`." The single public entry point is a constructor taking a `GraphQLSchema` and an optional `unvalidated` flag, and every build method returns an `ast.DocumentNode` that the caller serializes on demand. This separation means the same AST can be routed to a validator, a preserver, or a printer without any intermediate text form.

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L5-L24)

The dependency that makes this possible is pinned to `gql: ^1.0.1`, whose `ast.dart` supplies the node types and whose `language.dart` supplies both `parseString()` and `printNode()`. The builder imports these under the `ast` and `gql_lang` prefixes respectively, keeping node construction and text I/O visibly distinct in the source.

Sources: [pubspec.yaml](pubspec.yaml#L16-L16), [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L1-L3)

## The Public Construction Surface
Four build methods cover the full operation taxonomy, plus a fragment builder. Each accepts an `operationName`, a root `fieldName`, a list of `fields`, and operation-specific arguments. The table below summarizes the contract; note that only mutations require `inputVars`, while queries and subscriptions accept optional `args`.

| Method | Operation type | Required inputs | Optional inputs |
| --- | --- | --- | --- |
| `buildQueryDocument` | `query` | `operationName`, `fieldName`, `fields` | `args`, `fragmentSpreads`, `fragmentDefinitions` |
| `buildMutationDocument` | `mutation` | `operationName`, `fieldName`, `fields`, `inputVars` | `fragmentSpreads`, `fragmentDefinitions` |
| `buildSubscriptionDocument` | `subscription` | `operationName`, `fieldName`, `fields` | `args`, `fragmentSpreads`, `fragmentDefinitions` |
| `buildFragmentDocument` | fragment | `name`, `onType`, `fields` | — |

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L31-L214)

A subtle but important distinction governs fragments: `fragmentSpreads` carries **names only** (rendered as `FragmentSpreadNode`), whereas `fragmentDefinitions` carries the **full fragment text**, which is parsed via `gql_lang.parseString()` and merged into the document's definitions list. This lets a caller reference a fragment by name in the selection set while supplying its definition once at the document root.

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L26-L30), [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L73-L82)

## Anatomy of an Operation Document
The three operation builders are structurally identical — only the `OperationType` differs — so a single flow diagram captures all of them. The construction proceeds from arguments inward: variable definitions and argument nodes are derived from the args map, a selection set is built from the field list, and the operation node wraps a single root field.

```mermaid
flowchart TD
    A["args / inputVars map"] --> B["_buildVariableDefinition per entry"]
    A --> C["ArgumentNode(name, VariableNode) per entry"]
    B --> D["variableDefinitions list"]
    C --> E["argumentNodes list"]
    F["fields + fragmentSpreads"] --> G["_buildSelectionSet"]
    D --> H["OperationDefinitionNode(type, name, varDefs, selectionSet)"]
    E --> H
    G --> I["root FieldNode(fieldName, arguments, selectionSet)"]
    I --> H
    J["fragmentDefinitions text"] --> K["gql_lang.parseString → definitions"]
    H --> L["DocumentNode(definitions)"]
    K --> L
```

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L39-L83)

The query builder demonstrates the canonical pattern: it iterates the `args` map, and for each entry it appends both a variable definition and a matching argument node whose value is a `VariableNode` referencing that same name. The root field is then assembled with those arguments and the selection set, and the operation is appended to a definitions list that may be extended by parsed fragment definitions.

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L42-L82)

The mutation builder is the one asymmetry in the family: `inputVars` is a required positional map rather than an optional one, and it is iterated unconditionally with no null guard, reflecting the reality that a mutation without inputs is rarely meaningful.

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L98-L109)

## Variable Definitions and Recursive Type Nodes
Type rendering is where the AST approach pays its largest dividend. `_buildTypeNode` inspects the `GraphQLType` hierarchy and delegates to `_buildNullableTypeNode`, which recurses through `GraphQLListType` and `GraphQLNonNullType` wrappers to emit correctly nested `ListTypeNode` and `NamedTypeNode` structures with the `isNonNull` flag applied at the right level. The innermost named type is resolved through `type.innerType.name`, the same accessor the datasource generator uses elsewhere.

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L243-L264), [datasource_generator.dart](lib/src/datasource_generator.dart#L62-L62)

One non-obvious detail is documented directly in the source: `gql 1.0.1`'s printer null-asserts `defaultValue`, so `_buildVariableDefinition` must supply a non-null `DefaultValueNode(value: null)` even when no default exists. This is a defensive accommodation to the printer's implementation, not a semantic default.

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L230-L241)

## Selection Sets and the Nested-Field Parser
`_buildSelectionSet` handles two kinds of entries. A plain field name becomes a bare `FieldNode`; a field string containing `{` is routed to `_parseNestedField`. Fragment spread names are appended afterward as `FragmentSpreadNode` entries. A sibling helper, `_buildFieldSelectionSet`, produces a flat selection set for fragment definitions where nesting is not expected.

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L266-L298)

The nested-field parser is the most algorithmically interesting piece. Rather than trusting a full GraphQL parse of an arbitrary fragment string, it performs a **brace-depth scan** to extract the field name and its balanced selection content, then tokenizes the inner content at depth zero (respecting nested braces) and recurses. Every failure mode is guarded with a descriptive `ArgumentError`: missing braces, invalid field names, unbalanced braces, and empty selection sets each produce a distinct message identifying the offending input.

```mermaid
flowchart LR
    A["fieldSpec with {"] --> B["find first open brace"]
    B --> C["depth scan to matching close brace"]
    C --> D{"balanced?"}
    D -- no --> E["ArgumentError: unbalanced"]
    D -- yes --> F["tokenize inner at depth 0"]
    F --> G{"sub-field has {?"}
    G -- yes --> H["recurse _parseNestedField"]
    G -- no --> I["bare FieldNode"]
    H --> J["FieldNode with SelectionSetNode"]
    I --> J
```

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L300-L391)

The recursion is bounded by the input's own nesting depth, and the depth-zero tokenizer ensures that a sub-field like `author { id name }` is kept intact as a single token before being recursively parsed, rather than being split on its internal spaces.

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L350-L385)

## Serialization and the Unvalidated Header
`serialize()` is the single text-emission point. It joins `gql_lang.printNode(document)` with an optional two-line comment header when the builder was constructed with `unvalidated: true`. That header — `# UNVALIDATED — no schema cache available at generation time` plus a remediation hint — is the contract that downstream tooling keys on: the `DocumentsDartGenerator` strips any line starting with `#` before embedding content, so the marker never leaks into compiled Dart.

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L216-L226), [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L63-L68)

The behavior is verified directly in the test suite: the builder test asserts the header appears in unvalidated mode, and the Track 3.5 golden test asserts both the marker text and the "no schema cache available" phrase survive serialization.

Sources: [graphql_document_builder_test.dart](test/graphql_document_builder_test.dart#L80-L90), [track_3_5_golden_test.dart](test/track_3_5_golden_test.dart#L135-L149)

## Where Construction Sits in the Pipeline
The builder is the front of a three-stage flow. It emits a `.graphql` file, a `GraphQLValidator` consumes the resulting AST, and a `GqlFilePreserver` decides whether to keep or overwrite the file on regeneration. The Track 3.5 golden test exercises this exact sequence — build, serialize, decide, validate, edit, re-decide — confirming the AST is the shared currency across all three stages.

Sources: [track_3_5_golden_test.dart](test/track_3_5_golden_test.dart#L13-L58)

The builder's output is intentionally decoupled from compilation: `DocumentsDartGenerator` later scans the directory of `.graphql` files and wraps each into a `gql(...)` constant, meaning the AST builder never needs to know about Dart codegen. That boundary keeps construction testable in isolation, as the dedicated builder test demonstrates with six focused cases covering query, mutation, subscription, fragment, serialization, and unvalidated mode.

Sources: [graphql_document_builder_test.dart](test/graphql_document_builder_test.dart#L50-L135), [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L26-L81)

## Continuing the Tour
Having seen how documents are constructed, the natural next step is [Schema Validation and Variable Type Verification](16-schema-validation-and-variable-type-verification), which consumes the AST this page produces. To understand how user edits to generated files are respected, continue to [Non-Destructive Document Preservation and Unvalidated Fallbacks](17-non-destructive-document-preservation-and-unvalidated-fallbacks). For the compilation of these documents into Dart constants, see [Compiling DocumentNode Constants and Duplicate Detection](18-compiling-documentnode-constants-and-duplicate-detection). To see how the schema types flowing into `_buildTypeNode` are mapped and named, refer to [Schema Type Mapping and Identifier Naming Conventions](14-schema-type-mapping-and-identifier-naming-conventions).