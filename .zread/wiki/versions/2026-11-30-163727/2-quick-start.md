Welcome to **zuraffa_graphql** — the optional GraphQL companion package for the [Zuraffa](https://pub.dev/packages/zuraffa) framework. This page walks you through installing the package, creating your first GraphQL client, and generating a full-stack code slice from a schema. By the end, you will have a working GraphQL client wired into dependency injection and a set of typed Dart classes generated from your schema.

Sources: [README.md](README.md#L14-L57), [pubspec.yaml](pubspec.yaml#L1-L19)

## Prerequisites

Before you begin, ensure your development environment meets the following requirements:

| Requirement | Version | Notes |
|---|---|---|
| Dart SDK | `^3.11.0` | Declared in `pubspec.yaml` |
| zuraffa (core) | `^7.6.1` | Required peer dependency |
| Sibling checkout | `../zuraffa` | Optional development convention only — `pubspec.yaml` carries no `path:` override, so `dart pub get` resolves the hosted `^7.6.1`. See [Enabling the GraphQL Capability and Sibling Core Setup](3-enabling-the-graphql-capability-and-sibling-core-setup). |

If you are developing locally (not consuming from pub.dev), the documented convention is a sibling checkout of the core Zuraffa repository alongside this one — though the current `pubspec.yaml` has no `path:` override, so the hosted `^7.6.1` resolves without it (see [Enabling the GraphQL Capability and Sibling Core Setup](3-enabling-the-graphql-capability-and-sibling-core-setup)). The conventional directory layout looks like this:

```text
~/Developer/
├── zuraffa/           # core checkout (any branch)
└── zuraffa_graphql/   # this repository
```

Sources: [README.md](README.md#L59-L76), [pubspec.yaml](pubspec.yaml#L8-L27)

## Installation

Add the package to your Zuraffa project using the Dart package manager:

```bash
dart pub add zuraffa_graphql
```

Then enable the GraphQL capability in your Zuraffa project:

```bash
zfa plugin enable graphql
```

Once enabled, import the public API surface in your Dart files:

```dart
import 'package:zuraffa_graphql/zuraffa_graphql.dart';
```

This single import exposes all client, codegen, document, and validation classes — no additional imports are needed.

Sources: [README.md](README.md#L37-L57), [lib/zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L1-L21)

## Architecture Overview

The package is organized into four cooperating layers. The diagram below shows how a developer request flows from configuration through client creation to code generation:

```mermaid
graph TD
    subgraph Config["Configuration Layer"]
        A[GraphQLClientConfig] --> B[.zfa.json]
    end

    subgraph Client["Client Runtime"]
        C[GraphQLClientFactory] --> D[GraphQLClientProvider]
        D --> E[GraphQLClient]
        E --> F[SubscriptionStream]
        F --> G[SignalResult]
    end

    subgraph Codegen["Schema-Driven Codegen"]
        H[SliceOrchestrator] --> I[DatasourceGenerator]
        H --> J[DiGenerator]
        H --> K[Entity/DTO/Union Generators]
    end

    subgraph Tooling["Document Tooling"]
        L[GraphQLDocumentBuilder] --> M[DocumentsDartGenerator]
        N[GqlFilePreserver] --> O[GraphQLValidator]
    end

    B --> C
    H --> E
    L --> M
    M --> I
```

The **Configuration Layer** reads endpoint and header settings from `.zfa.json`. The **Client Runtime** assembles an HTTP/WebSocket client chain and exposes it through a lazy singleton provider. The **Codegen** layer uses `SliceOrchestrator` to produce entities, DTOs, unions, datasources, and DI registrations. The **Tooling** layer builds and validates `.graphql` documents from schema metadata.

Sources: [lib/src/client/graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L20-L104), [lib/src/client/graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L5-L61), [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L6-L48), [lib/src/gql/graphql_document_builder.dart](lib/src/gql/graphql_document_builder.dart#L5-L20)

## Step 1: Configure Your Client

Create or update the `.zfa.json` file in your project root with your GraphQL endpoint details:

```json
{
  "graphql": {
    "endpoint": "https://api.example.com/graphql",
    "subscriptions": true,
    "wsEndpoint": "wss://api.example.com/graphql",
    "headers": {
      "vendure-token": "{{VENDURE_TOKEN}}"
    }
  }
}
```

The `GraphQLClientConfig` class parses this JSON and provides type-safe access to each field. The `subscriptions` flag and `wsEndpoint` are optional — when omitted, the client uses HTTP only.

| Field | Type | Required | Default | Purpose |
|---|---|---|---|---|
| `endpoint` | `String` | Yes | `''` | HTTP GraphQL endpoint URL |
| `subscriptions` | `bool` | No | `false` | Enable WebSocket subscriptions |
| `wsEndpoint` | `String?` | No | `null` | WebSocket endpoint URL |
| `headers` | `Map<String,String>` | No | `{}` | Default HTTP headers |

Sources: [lib/src/client/graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L7-L45), [test/graphql_client_test.dart](test/graphql_client_test.dart#L5-L38)

## Step 2: Initialize the Client Provider

The `GraphQLClientProvider` is a lazy singleton that builds the `GraphQLClient` on first access. Initialize it during your application startup:

```dart
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

void main() {
  // Load config from .zfa.json (or construct directly)
  final config = GraphQLClientConfig.fromJson(configJson);

  // Initialize the provider — client is built lazily on first .client access
  GraphQLClientProvider.instance.initialize(config);
}
```

The provider throws a `StateError` if you access `.client` before calling `initialize()`. Once initialized, the same client instance is returned on every access until you call `dispose()`.

Sources: [lib/src/client/graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L14-L61), [test/graphql_client_test.dart](test/graphql_client_test.dart#L40-L84)

## Step 3: Run a Query or Mutation

With the client initialized, you can execute GraphQL operations using the standard `graphql_plus` API:

```dart
final client = GraphQLClientProvider.instance.client;

// Execute a query
final result = await client.query(
  QueryOptions(
    document: gql(r'''
      query GetProduct($id: ID!) {
        product(id: $id) {
          id
          name
          price
        }
      }
    '''),
    variables: {'id': '123'},
  ),
);

if (result.hasException) {
  print('Error: ${result.exception}');
} else {
  print('Product: ${result.data}');
}
```

The factory configures the client with `FetchPolicy.noCache` for both queries and mutations, ensuring fresh data on every operation.

Sources: [lib/src/client/graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L69-L103), [example/README.md](example/README.md#L1-L17)

## Step 4: Generate Code from a Schema

The `SliceOrchestrator` is the main entry point for schema-driven code generation. It reads a `GraphQLSchema` and produces a complete set of Dart files:

```dart
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

final orchestrator = SliceOrchestrator(
  schema: mySchema,
  outputDir: 'lib/graphql',
);

orchestrator.generateAll();

// Inspect what was generated
for (final file in orchestrator.generatedFiles) {
  print(file);
}
```

Alternatively, use the CLI command which handles schema loading from a file or endpoint:

```bash
# From a local schema.json file
zfa graphql generate --schema=schema.json --output=lib/graphql

# From a remote endpoint (with caching)
zfa graphql generate --endpoint=https://api.example.com/graphql --output=lib/graphql
```

| CLI Flag | Short | Default | Description |
|---|---|---|---|
| `--schema` | `-s` | — | Path to `schema.json` file |
| `--endpoint` | `-e` | — | GraphQL endpoint URL (uses `.zfa_cache`) |
| `--output` | `-o` | `lib/graphql` | Output directory |
| `--force` | `-f` | `false` | Force refresh schema from endpoint |
| `--verbose` | — | `false` | Print full error stack traces |

Sources: [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L6-L48), [lib/src/graphql_generate_command.dart](lib/src/graphql_generate_command.dart#L24-L118)

## Step 5: Understand the Generated Output

After running `generateAll()`, your output directory contains a structured set of files:

```text
lib/graphql/
├── entities/                  # GraphQL OBJECT types → Dart classes
│   ├── product.dart           #   class $Product { fromJson, toJson }
│   └── order.dart
├── dto/                       # GraphQL INPUT types → Dart DTOs
│   ├── product_list_options.dart
│   └── add_item_input.dart
├── unions/                    # GraphQL UNION types → sealed classes
│   └── add_item_to_order_result.dart
└── graphql_di.dart            # DI registrations (configureGraphqlDi)
```

The `SliceOrchestrator` generates four categories of output in sequence: **entities** from object types, **DTOs** from input types, **unions** from union types, and **DI registrations** that wire datasources and repositories into `ZuraffaContainer`. Introspection types (prefixed with `__`) are automatically skipped.

Sources: [lib/src/slice_orchestrator.dart](lib/src/slice_orchestrator.dart#L32-L111), [test/golden_test.dart](test/golden_test.dart#L16-L131)

## Working with Subscriptions

When subscriptions are enabled in your configuration, `SubscriptionStream<T>` converts a GraphQL subscription into a `SignalResult` that integrates with Zuraffa's reactive signal system:

```dart
final stream = SubscriptionStream<Product>(
  client: client,
  document: subscriptionDocument,
  parser: (data) => $Product.fromJson(data['productUpdated']),
);

// Use as a SignalResult for reactive UI updates
final signal = stream.toSignalResult();
```

The stream includes automatic retry logic: transient errors and stream completions trigger a reconnection after a 100ms delay, making it resilient for long-lived `watchXxx()` patterns.

Sources: [lib/src/client/subscription_stream.dart](lib/src/client/subscription_stream.dart#L5-L122)

## Feature Summary

| Category | Key Classes | Purpose |
|---|---|---|
| Client Wiring | `GraphQLClientFactory`, `GraphQLClientProvider`, `GraphQLClientConfig` | Build and manage the HTTP/WebSocket client |
| Subscriptions | `SubscriptionStream<T>`, `subscribeTo<T>()` | Reactive streams with auto-retry |
| Schema Codegen | `SliceOrchestrator`, `DatasourceGenerator`, `DiGenerator` | Generate entities, DTOs, unions, datasources, DI |
| Document Tooling | `GraphQLDocumentBuilder`, `DocumentsDartGenerator` | Build and compile `.graphql` documents |
| Validation | `GraphQLValidator` | Validate documents against schema |
| Preservation | `GqlFilePreserver` | Non-destructive regeneration of `.graphql` files |
| CLI | `GraphqlGenerateCommand` | `zfa graphql generate` command |

Sources: [lib/zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L9-L21), [README.md](README.md#L27-L35)

## Next Steps

Now that you have the package installed and a basic client running, continue your journey with these pages in order:

1. **[Enabling the GraphQL Capability and Sibling Core Setup](3-enabling-the-graphql-capability-and-sibling-core-setup)** — Deepen your understanding of the `.zfa.json` configuration and sibling checkout requirements.
2. **[Generating Your First Full-Stack GraphQL Slice](4-generating-your-first-full-stack-graphql-slice)** — Walk through a complete end-to-end generation with a real schema.
3. **[Configuring Client Endpoints, Headers, and Application Initialization](5-configuring-client-endpoints-headers-and-application-initialization)** — Master the provider lifecycle and DI integration patterns.

For a deeper architectural understanding, explore the **Deep Dive** sections covering [Client Factory and HTTP/WebSocket Link Routing](6-client-factory-and-http-websocket-link-routing) and [The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline).