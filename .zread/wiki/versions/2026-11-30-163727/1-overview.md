Welcome to **zuraffa_graphql**, the optional GraphQL capability package for the [Zuraffa](https://pub.dev/packages/zuraffa) application framework. This page is your map of the whole package: what it contains, how its pieces fit together, and the order in which you should read the rest of the documentation. It deliberately stays high-level — every subsystem mentioned here has its own dedicated page in the catalog for the details.

The package exists for one architectural reason: to keep the heavyweight `graphql`/`gql` dependency stack out of applications that never talk to a GraphQL server. Rather than bundling that stack into the core `zuraffa` package, the GraphQL surface was split into this standalone companion, so core-only consumers stay lean. Everything you see here — the client runtime, the schema-driven code generator, and the `.gql` document tooling — is the content of that split.

Sources: [README.md](README.md#L14-L25), [lib/zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L1-L7), [pubspec.yaml](pubspec.yaml#L1-L19)

## What This Package Does

At the highest level, zuraffa_graphql delivers three cooperating capabilities. **Client wiring** assembles a live `GraphQLClient` from configuration and routes queries, mutations, and subscriptions over the correct transport. **Schema-driven codegen** turns a GraphQL schema into fully implemented Dart datasource classes, DI registrations, and supporting types. **`.gql` document tooling** builds, validates, and compiles GraphQL documents into typed `DocumentNode` constants without ever throwing away your hand edits.

The single public entry point is the library barrel file, which re-exports exactly twelve source files — this is the entire surface area you import when you write `import 'package:zuraffa_graphql/zuraffa_graphql.dart';`.

Sources: [lib/zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L9-L20), [example/README.md](example/README.md#L1-L16)

## Architecture at a Glance

The diagram below shows how a single command flows through the package. A developer (or the core `zfa` tool) invokes the CLI; the command loads a schema and hands it to the **SliceOrchestrator**, which fans out to the specialized generators. In parallel, the **client runtime** and **document tooling** provide the pieces that generated code depends on at build time and at run time.

```mermaid
flowchart TD
    CLI["bin/zuraffa_graphql.dart<br/>CommandRunner entrypoint"]
    CMD["GraphqlGenerateCommand<br/>--schema / --endpoint / --output"]
    ORCH["SliceOrchestrator<br/>generateAll()"]
    GEN["Generators<br/>Datasource · DI · Entities · DTOs · Unions"]
    DOC["Document tooling<br/>Builder · DocumentsDartGenerator · NamingUtils"]
    VAL["GraphQLValidator<br/>schema + variable checks"]
    PRES["GqlFilePreserver<br/>preserve / overwrite / generate"]
    RT["Client runtime<br/>Factory · Provider · SubscriptionStream"]

    CLI --> CMD --> ORCH --> GEN
    ORCH --> DOC
    DOC --> VAL
    VAL --> PRES
    GEN -. "generated code depends on" .-> RT
```

Read the diagram left-to-right as *generate-time* and bottom as *run-time*: the CLI and orchestrator produce code, while the client runtime is what that generated code calls when your app actually runs.

Sources: [bin/zuraffa_graphql.dart](bin/zuraffa_graphql.dart#L11-L17), [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L31-L99), [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L31-L48)

## The Four Subsystems

The package organizes into four conceptual groups. The table below is your decision guide for where to look when you have a task in front of you.

| Subsystem | Key types | What it is for | Where to start |
|-----------|-----------|----------------|----------------|
| **Client runtime** | `GraphQLClientFactory`, `GraphQLClientProvider`, `SubscriptionStream<T>`, `GraphQLClientConfig` | Build and lazily own a configured client; route HTTP vs WebSocket; adapt subscriptions to `SignalResult` | [Client Factory and HTTP/WebSocket Link Routing](6-client-factory-and-http-websocket-link-routing) |
| **Schema-driven codegen** | `SliceOrchestrator`, `DatasourceGenerator`, `DiGenerator` | Turn a schema into entities, DTOs, unions, datasources, and DI registrations | [The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline) |
| **Document tooling** | `GraphqlDocumentBuilder`, `DocumentsDartGenerator`, `NamingUtils` | Build documents from typed AST nodes, compile them to `DocumentNode` constants, name them deterministically | [AST-Based GraphQL Document Construction](15-ast-based-graphql-document-construction) |
| **Validation & preservation** | `GraphQLValidator`, `GqlFilePreserver` | Verify documents against the schema; never clobber valid user edits | [Schema Validation and Variable Type Verification](16-schema-validation-and-variable-type-verification) |

Sources: [lib/zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L9-L20), [lib/src/client/graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L55-L104), [lib/src/datasource_generator.dart](lib/src/datasource_generator.dart#L20-L48)

## Project Structure

The repository is intentionally small and flat under `lib/`, with each file mapping cleanly to one responsibility. Here is the layout you will navigate as you go deeper.

```text
.
├── bin/
│   └── zuraffa_graphql.dart        # standalone CLI entrypoint
├── lib/
│   ├── zuraffa_graphql.dart        # public barrel (12 exports)
│   └── src/
│       ├── client/                 # runtime: factory, provider, subscription stream
│       ├── gql/                    # document builder, documents generator, naming
│       ├── preservers/             # non-destructive .gql file handling
│       ├── validators/             # schema + variable validation
│       ├── datasource_generator.dart
│       ├── di_generator.dart
│       ├── graphql_generate_command.dart
│       └── slice_orchestrator.dart
├── test/                           # golden + unit + regression suites
└── scripts/local_ci.sh             # runs the CI gate locally
```

Sources: [lib/zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L9-L20), [bin/zuraffa_graphql.dart](bin/zuraffa_graphql.dart#L1-L17), [scripts/local_ci.sh](scripts/local_ci.sh#L1-L12)

## How the Pieces Cooperate

Two flows are worth internalizing early, because every deeper page is a zoom into one of them.

The **generation flow** begins when `GraphqlGenerateCommand` loads a schema — either from a `--schema` JSON file or a cached `--endpoint` fetch — and constructs a `SliceOrchestrator`. The orchestrator's `generateAll()` method runs a fixed sequence: entities from OBJECT types, DTOs from INPUT types, unions from UNION types, then DI registrations derived from the query root. Each generated file is written through a `force`-aware guard so existing files are skipped unless you opt in.

The **runtime flow** is what generated datasources use in production. `GraphQLClientProvider` lazily builds a `GraphQLClient` on first access via `GraphQLClientFactory`, which chains an `HttpLink` for queries and mutations and, when subscriptions are enabled, splits subscription operations onto a `WebSocketLink`. `SubscriptionStream<T>` then adapts the raw subscription stream into a resilient `SignalResult` that survives transient errors.

Sources: [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L60-L99), [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L50-L111), [lib/src/client/graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L34-L48), [lib/src/client/subscription_stream.dart](lib/src/client/subscription_stream.dart#L59-L121)

## Requirements and Quality Gates

Before you run anything, note the environment contract: the package targets the Dart SDK `^3.11.0` and depends on the hosted `zuraffa: ^7.6.1`, which `dart pub get` resolves from pub.dev with no local override. The repository's README also documents a sibling core checkout at `../zuraffa` as the development convention, but the current `pubspec.yaml` carries no `path: ../zuraffa` override — [Enabling the GraphQL Capability and Sibling Core Setup](3-enabling-the-graphql-capability-and-sibling-core-setup) traces that drift precisely and is the authority on whether the sibling layout is actually wired in. Continuous integration runs a three-step gate: `dart format`, `dart analyze`, and `dart test`. The same gate can be executed locally through `scripts/local_ci.sh`, which parses the workflow file at run time rather than duplicating it.

Sources: [pubspec.yaml](pubspec.yaml#L8-L27), [README.md](README.md#L59-L76), [.github/workflows/ci.yml](.github/workflows/ci.yml#L12-L39), [scripts/local_ci.sh](scripts/local_ci.sh#L1-L12)

## Suggested Reading Path

If you are brand new, follow the **Get Started** pages in order — they build one running example from zero:

1. [Quick Start](2-quick-start) — install and confirm the toolchain.
2. [Enabling the GraphQL Capability and Sibling Core Setup](3-enabling-the-graphql-capability-and-sibling-core-setup) — wire the capability into a Zuraffa project.
3. [Generating Your First Full-Stack GraphQL Slice](4-generating-your-first-full-stack-graphql-slice) — run your first generation.
4. [Configuring Client Endpoints, Headers, and Application Initialization](5-configuring-client-endpoints-headers-and-application-initialization) — make the generated code talk to a real server.

Once the basics click, the **Deep Dive** section is organized into four tracks that mirror the subsystems above — client runtime, schema-driven codegen, document tooling, and CLI/integration/quality gates — so you can jump straight to the track that matches your task.