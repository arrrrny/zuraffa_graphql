Regeneration is the moment where a code generator either earns or destroys a developer's trust. `zuraffa_graphql` resolves that tension for `.graphql` documents with a single small class — `GqlFilePreserver` — that answers one question: *given this file on disk, this freshly generated content, and this schema, what should happen?* The answer is a three-valued `PreserverAction`, and the decision is derived from **validity rather than existence**. This page documents that decision ladder, the `# UNVALIDATED` marker that lets documents survive a schema-less generation pass, and the precise boundary where preservation stops being the toolchain's responsibility and becomes the caller's.

Sources: [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L7-L31), [zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L18-L18)

## First Principles: Preservation Is a Property of Validity, Not of Age

Conventional generators protect user edits with a blunt rule: *if the file exists, skip it*. That rule is safe but useless — it means a schema change can never propagate into a document, and a half-broken file stays broken forever. The inverse rule (*always overwrite*) is convenient and hostile. `GqlFilePreserver` replaces both with a semantic test: the existing file is kept **if and only if it still parses and still validates against the schema currently in hand**. Under that rule, "the user's edits survive" and "the document stays schema-true" are not competing goals; they are the same goal, because an edit that breaks the schema is precisely an edit the generator is allowed to reclaim.

The class holds exactly one dependency — a non-nullable `GraphQLSchema` — and no configuration, no cache, and no state between calls. There is deliberately no "preserver without a schema" mode: if you have no schema, you cannot decide, and the fallback path for that situation lives one layer up in the document builder instead.

Sources: [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L21-L31), [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L17-L20)

## The Five-Gate Decision Ladder

`decide()` is a short-circuiting sequence of five gates. Order is load-bearing: each gate is cheaper and more authoritative than the ones below it, and the first match wins.

```mermaid
flowchart TD
    START["decide(filePath, newContent, force)"] --> F{"force == true?"}
    F -- yes --> OW["PreserverAction.overwrite"]
    F -- no --> EX{"file existsSync()?"}
    EX -- no --> GEN["PreserverAction.generate"]
    EX -- yes --> READ["existingContent = readAsStringSync()"]
    READ --> UNV{"content contains<br/>'# UNVALIDATED'?"}
    UNV -- yes --> OW
    UNV -- no --> PARSE["parseString(existingContent)<br/>+ GraphQLValidator.validate()"]
    PARSE -- "throws (parse error)" --> OW
    PARSE -- "zero error-severity entries" --> PRE["PreserverAction.preserve"]
    PARSE -- "≥1 error-severity entry" --> OW
```

| Order | Gate | Condition | Decision | Rationale |
|---|---|---|---|---|
| 1 | Force | `force: true` | `overwrite` | Explicit human intent overrides every inference |
| 2 | Existence | `!file.existsSync()` | `generate` | Nothing to preserve; first run |
| 3 | Marker | content contains `# UNVALIDATED` | `overwrite` | A schema is now available, so the provisional file must be re-validated for real |
| 4 | Validity | parses **and** zero `error`-severity findings | `preserve` | User edits are still schema-true — keep them verbatim |
| 5 | Fallback | anything else, including a thrown parse error | `overwrite` | Unknown or broken state is not worth keeping |

Sources: [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L27-L64)

Two details in that ladder are easy to miss. First, gate 4 is the only gate that produces `preserve`, and it is guarded by a `try`/`catch` whose `catch` branch returns `overwrite` — a syntactically broken file is treated as invalid rather than as an error, so a malformed hand edit never wedges the pipeline. Second, the `newContent` parameter is accepted by `decide()` but never read; the decision depends only on the file on disk, the schema, and `force`. `newContent` matters exclusively to `apply()`, which is the write-side counterpart.

Sources: [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L27-L64), [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L66-L77)

## Applying the Decision Without a Second Round Trip

`decide()` and `apply()` are separate entry points so that callers who only need a policy answer (logging, dry runs, tests) never touch the filesystem for writes. `apply()` composes the two: it calls `decide()`, then either re-reads the existing file for `preserve` or returns the generated `newContent` for both `overwrite` and `generate`.

| Action | `apply()` returns | Filesystem effect | Who should write |
|---|---|---|---|
| `preserve` | current on-disk content, re-read | none — caller may skip the write entirely | caller (or nobody) |
| `overwrite` | `newContent` | truncate + replace | caller |
| `generate` | `newContent` | create (with `recursive: true` if needed) | caller |

The class never writes on its own behalf. `apply()` is a pure function of disk state plus arguments, which is what makes the golden test able to assert a full generate → edit → regenerate cycle without any cleanup between steps beyond a temp directory.

Sources: [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L66-L93), [track_3_5_golden_test.dart](test/track_3_5_golden_test.dart#L13-L58)

## The `# UNVALIDATED` Marker and Its Lifecycle

The fallback path exists because generation and validation can be decoupled in time. `GraphQLDocumentBuilder` accepts an `unvalidated` flag, and when it is set, `serialize()` prepends a two-line comment header — `# UNVALIDATED — no schema cache available at generation time` plus a remediation hint — before the printed AST. The document is real, parseable GraphQL; it is simply **provisional**, produced without a schema cache to check it against.

```mermaid
stateDiagram-v2
    [*] --> Provisional: builder(unvalidated: true)<br/>serialize()
    Provisional --> Validated: schema becomes available<br/>decide() → overwrite
    Provisional --> Provisional: regenerated again<br/>without schema
    Validated --> Preserved: user edits,<br/>still valid
    Validated --> Reclaimed: user edits break schema<br/>or --force
    Preserved --> Preserved: every subsequent run
    Reclaimed --> Validated: regenerated content
```

The marker is a one-way ratchet. A provisional file can never be *preserved* — gate 3 fires before validation is even attempted — so the first run that has a schema always replaces it. This is the mechanism that makes "generate now, validate later" safe: the debt is recorded in the artifact itself, not in someone's memory.

| Property | Value |
|---|---|
| Emitted by | `GraphQLDocumentBuilder.serialize()`, only when `unvalidated: true` |
| Exact text | `# UNVALIDATED — no schema cache available at generation time` |
| Detected by | `existingContent.contains('# UNVALIDATED')` — substring match anywhere in the file |
| Detected in | `GqlFilePreserver.decide()`, gate 3, before any parse or validation |
| Effect | unconditional `overwrite` |
| Reaches generated Dart? | No — `DocumentsDartGenerator` strips every line starting with `#` before embedding |

Sources: [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L20-L24), [graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L216-L226), [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L44-L47), [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L63-L68)

That last row is the quiet half of the design. Because the marker is stripped at compile time alongside all other comment lines, a provisional document produces exactly the same `documents.dart` constant as a validated one — the fallback is invisible to the runtime and visible only to the toolchain. The trade-off is that the strip is indiscriminate: any comment you write in a `.graphql` file is dropped from the compiled Dart string, so comments in those files are for humans and tooling, never for the generated source.

Sources: [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L63-L81)

## What Counts as "Still Valid"

Gate 4 delegates to `GraphQLValidator` and then applies a severity filter, and that filter is the single most consequential line in the preserver: preservation is blocked only by entries whose severity is `error`. Warnings do not block. In practice the validator emits exactly one warning class — *variable defined but never used* — which means a document with a vestigial variable declaration is still preserved rather than silently rewritten.

| Validator output | Severity | Preserver verdict |
|---|---|---|
| no findings | — | `preserve` |
| unused variable declaration | `warning` | `preserve` |
| unknown field on a type | `error` | `overwrite` |
| unknown argument on a field | `error` | `overwrite` |
| variable/argument type mismatch | `error` | `overwrite` |
| missing root type for the operation | `error` | `overwrite` |
| fragment type condition invalid | `error` | `overwrite` |
| unparseable text | thrown, caught | `overwrite` |

Sources: [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L49-L61), [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L136-L145), [graphql_validator.dart](lib/src/validators/graphql_validator.dart#L295-L314)

The full validation surface — canonical type-string comparison, recursive field descent, inline object-type resolution — is documented separately in [Schema Validation and Variable Type Verification](16-schema-validation-and-variable-type-verification). What matters here is only the contract the preserver depends on: a `List<ValidationError>` whose `error` entries are a veto.

## The Integration Boundary: Who Actually Calls This

This is the sharpest edge of the feature, and the one most likely to surprise a reader coming from the CLI. `GqlFilePreserver` is exported from the package barrel, but **nothing inside `lib/` calls it** — not `SliceOrchestrator`, not `GraphqlGenerateCommand`. The class documentation names the real caller: `zfa make Product --gql`, the host CLI in the sibling `zuraffa` package, which links this library and invokes the preserver around its own document-writing step.

| Path | Protection mechanism | Granularity | Schema-aware |
|---|---|---|---|
| `SliceOrchestrator._writeFile` | `if (!force && file.existsSync()) return;` | per file, existence only | no |
| `GraphqlGenerateCommand --force` | forwarded as `SliceOrchestrator.force` | global | no |
| `GqlFilePreserver.decide` | five-gate ladder | per file, validity-aware | yes |

The orchestrator's own guard is the blunt "skip if it exists" rule, inherited from the generator that writes entities, DTOs, unions, and DI registrations. That is coherent: those artifacts are *generated code* with no expectation of hand editing, so existence is a sufficient proxy for "leave it alone." Documents are the opposite — they are the one artifact you are expected to edit — which is exactly why they get a dedicated, validity-aware class rather than a flag on the shared writer. If you are wiring preservation into your own build script, you must construct the preserver yourself with the same `GraphQLSchema` instance you used for generation; there is no automatic hook.

Sources: [zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L18-L18), [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L9-L20), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L113-L121), [graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L44-L58)

## Sharp Edges and Failure Modes

Every item below is observable in the current implementation and is not compensated for elsewhere in the package.

| Behavior | Consequence | Mitigation |
|---|---|---|
| Marker detected by raw substring `contains` | the literal text `# UNVALIDATED` anywhere — including inside a description string — forces overwrite | keep the marker as the first line and do not quote it in content |
| `newContent` unused by `decide()` | you cannot influence the decision by passing different content; only disk state matters | write first, then decide, or reason about disk state |
| `apply()` re-reads the file on `preserve` | a concurrent write between `decide()` and `apply()` is picked up silently | treat the pair as non-atomic; avoid concurrent generators |
| Parse failure is swallowed into `overwrite` | a malformed file is replaced with no diagnostic surfaced to the caller | validate and log separately if you need the error text |
| No schema-less preserver constructor | you cannot ask "should I keep this?" without a schema | use `unvalidated: true` on the builder and let gate 3 handle it later |
| Comment stripping is indiscriminate | all `#` lines vanish from compiled Dart | put explanatory comments in the `.graphql` file only if humans are the audience |
| Not wired into `SliceOrchestrator` | CLI regeneration does not preserve documents by itself | call `GqlFilePreserver` explicitly in your build step |

Sources: [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L27-L81), [documents_dart_generator.dart](lib/src/gql/documents_dart_generator.dart#L63-L68), [slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L113-L121)

## Using the Preserver Directly

The intended call shape is two lines, and the pattern below mirrors both the class documentation and the golden test that exercises the full lifecycle.

```dart
final preserver = GqlFilePreserver(schema: schema);

// Inspect the policy without writing:
final action = preserver.decide('lib/graphql/get_product.graphql', newContent);
switch (action) {
  case PreserverAction.preserve:
    break; // leave the user's file untouched
  case PreserverAction.overwrite:
  case PreserverAction.generate:
    File('lib/graphql/get_product.graphql')
      ..createSync(recursive: true)
      ..writeAsStringSync(newContent);
}

// Or collapse both steps into one call:
final finalContent = preserver.apply(path, newContent, force: false);
```

The behavior is pinned by five unit tests — one per gate — and by a golden test that walks the whole arc: generate, validate, hand-edit, regenerate (expecting `preserve`), then `--force` (expecting `overwrite`). A separate golden test asserts the provisional path, checking that an `unvalidated: true` builder emits both the `# UNVALIDATED` marker and the `no schema cache available` phrase.

Sources: [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L16-L20), [gql_file_preserver.dart](lib/src/preservers/gql_file_preserver.dart#L66-L77), [gql_file_preserver_test.dart](test/gql_file_preserver_test.dart#L20-L67), [track_3_5_golden_test.dart](test/track_3_5_golden_test.dart#L135-L149)

## Where to Go Next

Preservation decides whether a document survives; it does not decide how the document is named or compiled. Follow [Compiling DocumentNode Constants and Duplicate Detection](18-compiling-documentnode-constants-and-duplicate-detection) for the `documents.dart` step that consumes preserved files and strips their comments, or return to [AST-Based GraphQL Document Construction](15-ast-based-graphql-document-construction) for the builder whose `unvalidated` flag produces the marker in the first place. For the end-to-end walkthrough that embeds this behavior in a real slice, see [Generating Your First Full-Stack GraphQL Slice](4-generating-your-first-full-stack-graphql-slice).