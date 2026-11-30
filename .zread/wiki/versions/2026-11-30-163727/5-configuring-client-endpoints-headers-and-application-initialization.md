This page is the bridge between a freshly generated GraphQL slice and a running application. Once you have generated your first full-stack slice, the generated code contains a `GraphQLClient` reference but no concrete endpoint, no auth headers, and no wiring into your app's dependency-injection container. This page shows you how to supply that missing configuration, how the runtime assembles the underlying client from it, and the exact order in which you must initialize things during application startup so that queries, mutations, and subscriptions all resolve correctly.

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L1-L53), [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L1-L33)

## The Configuration Model

Everything starts from a single immutable value object, `GraphQLClientConfig`. It carries four pieces of information the runtime needs: the HTTP `endpoint`, an optional WebSocket `wsEndpoint`, a `headers` map, and a `subscriptions` flag that decides whether the WebSocket transport is activated. A fifth field, `httpClient`, exists for advanced injection but is not populated from JSON.

The configuration can be constructed directly in Dart, or parsed from your project's `.zfa.json` file via the `fromJson` factory. The JSON path nests everything under a top-level `graphql` key, and every field except `endpoint` is optional with a safe default — `subscriptions` defaults to `false`, `wsEndpoint` to `null`, and `headers` to an empty map.

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L20-L45), [graphql_client_test.dart](test/graphql_client_test.dart#L5-L38)

| Field | Type | Default | Purpose |
| --- | --- | --- | --- |
| `endpoint` | `String` | `''` | HTTP URL for queries and mutations |
| `subscriptions` | `bool` | `false` | Enables the WebSocket transport |
| `wsEndpoint` | `String?` | `null` | WebSocket URL, required when `subscriptions` is `true` |
| `headers` | `Map<String,String>` | `{}` | Applied to every HTTP request (e.g. auth tokens) |
| `httpClient` | `http.Client?` | `null` | Optional custom HTTP client (not read from JSON) |

The `.zfa.json` shape that `fromJson` expects looks like this:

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

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L5-L19)

## How the Factory Assembles the Client

`GraphQLClientFactory.build` translates a `GraphQLClientConfig` into a live `GraphQLClient`. It always creates an `HttpLink` bound to your `endpoint`, applying your `headers` as `defaultHeaders` so that every outgoing request carries them automatically. When — and only when — `subscriptions` is `true` **and** a `wsEndpoint` is present, it additionally creates a `WebSocketLink` and combines the two with `Link.split`, routing subscription operations to the WebSocket and everything else to HTTP.

The factory returns a `GraphQLClientBuildResult` bundling both the client and the optional `wsLink`. The `wsLink` is surfaced separately because it owns a socket that must be disposed when the client is torn down — the factory deliberately does not hide that lifecycle from you.

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L55-L104)

```mermaid
flowchart TD
    A["GraphQLClientConfig"] --> B["GraphQLClientFactory.build"]
    B --> C["HttpLink(endpoint, defaultHeaders)"]
    C --> D{"subscriptions == true<br/>AND wsEndpoint != null?"}
    D -- "No" --> E["link = httpLink"]
    D -- "Yes" --> F["WebSocketLink(wsEndpoint)"]
    F --> G["Link.split: subscription -> WS<br/>everything else -> HTTP"]
    G --> H["GraphQLClientBuildResult(client, wsLink)"]
    E --> H
```

The client is created with a `GraphQLCache` and `noCache` fetch policies for both queries and mutations, meaning results are always fetched fresh rather than served from cache. This is a deliberate default for a code-generation runtime where the generated datasources own their own state semantics.

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L92-L102)

## Application Initialization Sequence

The runtime uses a lazy singleton, `GraphQLClientProvider`, to bridge configuration and consumption. You never build the client yourself; you call `initialize(config)` during startup, and the actual `GraphQLClient` is constructed on first access. This separation is what lets your generated `configureGraphqlDi()` register a `GraphQLClient` in the DI container *before* any network resource is allocated.

The initialization contract has three rules worth internalizing. First, `initialize` must be called before anything reads `client`, otherwise a `StateError` is thrown with a message telling you exactly that. Second, the client is built lazily and memoized — repeated reads of `client` return the identical instance. Third, calling `initialize` again (or `dispose`) tears down the current client and its WebSocket link, so the next read rebuilds against the new configuration.

Sources: [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L24-L60), [graphql_client_test.dart](test/graphql_client_test.dart#L40-L84)

```mermaid
sequenceDiagram
    participant App
    participant Provider as GraphQLClientProvider
    participant Factory as GraphQLClientFactory
    participant DI as ZuraffaContainer

    App->>Provider: initialize(config)
    Note over Provider: stores config, resets client to null
    App->>DI: configureGraphqlDi()
    DI->>Provider: registerSingleton(() => provider.client)
    Note over DI: registration is lazy, no client built yet
    App->>Provider: resolve GraphQLClient (first read)
    Provider->>Factory: build(config)
    Factory-->>Provider: client + wsLink
    Provider-->>App: memoized GraphQLClient
```

## Step-by-Step: Wiring It Into Your App

The recommended startup order is: parse or construct your config, initialize the provider, then invoke the generated `configureGraphqlDi()` so the container can resolve the client and every generated datasource/repository pair. Because the DI registration closure only reads `provider.client` when the container actually resolves it, you can safely register everything up front and let the first real use trigger the build.

```dart
import 'package:zuraffa_graphql/zuraffa_graphql.dart';
// generated file:
// import 'src/data/graphql_di.dart';

Future<void> bootstrap() async {
  // 1. Build configuration (from .zfa.json or directly).
  final config = GraphQLClientConfig.fromJson(loadZfaJson());
  //    ...or: const GraphQLClientConfig(
  //            endpoint: 'https://api.example.com/graphql');

  // 2. Initialize the lazy provider BEFORE anything reads the client.
  GraphQLClientProvider.instance.initialize(config);

  // 3. Register the client + datasources + repositories into DI.
  configureGraphqlDi();

  // 4. Resolve and use — the client is built on this first access.
  final client = ZuraffaContainer.instance.resolve<GraphQLClient>();
}
```

Sources: [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L5-L29), [di_generator.dart](lib/src/di_generator.dart#L35-L59)

The generated `configureGraphqlDi()` is what connects the provider to the container. It registers `GraphQLClient` as a singleton whose factory returns `GraphQLClientProvider.instance.client`, then registers each `$<Name>Datasource` and `<Name>Repository` pair, resolving the client and datasource from the container respectively. The generated module imports `package:graphql_plus/graphql_plus.dart` specifically — the forked client — not stock `graphql`.

Sources: [di_generator.dart](lib/src/di_generator.dart#L17-L112), [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L76-L89)

## Headers, Auth, and the Subscriptions Toggle

Headers are the primary mechanism for authentication. Because the factory passes your `headers` map straight into `HttpLink.defaultHeaders`, any token you place there is attached to every HTTP query and mutation without further code. Note that headers apply to the HTTP transport only; the WebSocket link is constructed from `wsEndpoint` alone and does not receive the same header map, so token-bearing subscription flows must be handled at the WebSocket layer.

The `subscriptions` flag has a code-generation consequence as well as a runtime one. When it is `false`, generated `watchXxx` methods become stubs that print a "subscriptions disabled in .zfa.json" message instead of opening a stream; when `true` with a valid `wsEndpoint`, they call the runtime `subscribeTo` extension. This means the same `.zfa.json` toggle governs both the shape of your generated code and the transport chosen at runtime.

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L69-L90), [datasource_generator.dart](lib/src/datasource_generator.dart#L30-L33), [datasource_generator.dart](lib/src/datasource_generator.dart#L555-L561)

## Troubleshooting

| Symptom | Likely Cause | Fix |
| --- | --- | --- |
| `StateError: GraphQLClientProvider not initialized` | `client` read before `initialize()` | Call `GraphQLClientProvider.instance.initialize(config)` first |
| Subscriptions never connect | `subscriptions` false or `wsEndpoint` null | Set both `subscriptions: true` and a `wsEndpoint` in `.zfa.json` |
| Auth header missing on requests | Header only set for HTTP, not WS | Confirm header is in `headers`; handle WS auth separately |
| Config change has no effect | Same client instance reused | Call `initialize()`/`dispose()` to force a rebuild |
| Stale cached data | — | Intended: client uses `noCache` policies by default |

Sources: [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L35-L48), [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L78-L99), [graphql_client_test.dart](test/graphql_client_test.dart#L69-L83)

## Where to Go Next

Now that your client is configured and initialized, follow the runtime deeper to understand how the factory routes HTTP versus WebSocket traffic in [Client Factory and HTTP/WebSocket Link Routing](6-client-factory-and-http-websocket-link-routing), how the lazy singleton lifecycle interacts with the DI provider in [Lazy Client Lifecycle and Dependency Injection Provider](7-lazy-client-lifecycle-and-dependency-injection-provider), and how subscriptions become resilient, signal-compatible streams in [Resilient Subscription Streams and SignalResult Adaptation](8-resilient-subscription-streams-and-signalresult-adaptation). To see how the `configureGraphqlDi()` you invoked here is actually generated, continue to [Dependency Injection Registration Generation](13-dependency-injection-registration-generation).