Every generated datasource in a Zuraffa GraphQL slice depends on a single `GraphQLClient`, and that client is not assembled by hand — it is produced by a pure, side-effect-free factory from a declarative configuration object. This page documents that assembly step: how `GraphQLClientConfig` captures endpoint and header intent, how `GraphQLClientFactory` translates it into a chained `Link` graph, and how the `Link.split` predicate decides whether a given operation travels over HTTP or WebSocket. Understanding this boundary matters because it is the only place in the package where transport topology is decided; everything downstream (datasources, repositories, DI registrations) simply receives an already-wired client.

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L55-L63), [datasource_generator.dart](lib/src/datasource_generator.dart#L104-L111)

## The Configuration Surface

`GraphQLClientConfig` is an immutable value object with five fields, only one of which is semantically mandatory. `endpoint` is required by the constructor but defaults to an empty string when parsed from JSON, so a malformed `.zfa.json` degrades to a client that will fail at request time rather than at parse time. `subscriptions` is a boolean gate defaulting to `false`, `wsEndpoint` is nullable, `headers` defaults to a `const {}` map, and `httpClient` is a nullable `package:http` client reserved for injection.

The `fromJson` factory reads exclusively from a nested `graphql` key, treating a missing `graphql` object as an empty map rather than an error. This is the contract that lets the same configuration file drive both code generation and runtime wiring.

| Field | Type | Default | Role in link assembly |
| --- | --- | --- | --- |
| `endpoint` | `String` | `''` | URL passed to `HttpLink` |
| `subscriptions` | `bool` | `false` | Gate for creating a `WebSocketLink` |
| `wsEndpoint` | `String?` | `null` | URL passed to `WebSocketLink` |
| `headers` | `Map<String, String>` | `{}` | Applied as `HttpLink.defaultHeaders` |
| `httpClient` | `http.Client?` | `null` | Injected transport for `HttpLink` |

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L20-L45), [graphql_client_test.dart](test/graphql_client_test.dart#L5-L38)

Note the asymmetry between `headers` and `httpClient`: headers survive a JSON round-trip, `httpClient` does not. The JSON factory never populates it, which makes it a programmatic-only seam intended for tests or for callers that need a custom `http.Client` (interceptors, proxy configuration, connection pooling). Because `GraphQLClientConfig` has a `const` constructor, a config carrying an injected client must be built directly rather than deserialized.

## Link Assembly and the Split Predicate

`GraphQLClientFactory.build` is a `const`-constructible factory with a single method that always produces an `HttpLink` and conditionally produces a `WebSocketLink`. The routing decision hinges on a conjunction: both `config.subscriptions == true` **and** `config.wsEndpoint != null`. If either condition fails, no WebSocket link exists and the client receives the bare `HttpLink`. This is a deliberate fail-safe — enabling subscriptions without supplying a socket URL yields a working HTTP-only client instead of a runtime crash on the first subscribe call.

When both conditions hold, the factory constructs a `WebSocketLink` and wraps the two links in `Link.split`. The predicate inspects `request.operation.getOperationType()` and returns `true` only for `OperationType.subscription`. Everything else — queries and mutations alike — falls through to the second link.

```mermaid
flowchart TD
    A["GraphQLClientConfig"] --> B["HttpLink(endpoint)<br/>defaultHeaders: headers<br/>httpClient: injected?"]
    B --> C{"subscriptions<br/>&&<br/>wsEndpoint != null"}
    C -- "no" --> D["link = httpLink"]
    C -- "yes" --> E["WebSocketLink(wsEndpoint)"]
    E --> F["Link.split(predicate, wsLink, httpLink)"]
    F --> G{"request.operation<br/>type == subscription?"}
    G -- "yes" --> H["WebSocketLink"]
    G -- "no" --> I["HttpLink"]
    D --> J["GraphQLClient(link, GraphQLCache,<br/>noCache policies)"]
    H --> J
    I --> J
```

The resulting `GraphQLClient` is constructed with a fresh `GraphQLCache` and `DefaultPolicies` that pin both `query` and `mutate` to `FetchPolicy.noCache`. This means the client never serves stale cached documents; freshness is the responsibility of the reactive layer (signals and streams) rather than the cache.

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L69-L103)

## The Build Result and WebSocket Ownership

`build` does not return a bare client. It returns `GraphQLClientBuildResult`, a two-field value object pairing the `client` with a nullable `wsLink`. This shape exists because `WebSocketLink` holds a live socket that requires explicit disposal, while `GraphQLClient` itself has no `dispose` contract in this stack. Handing the socket back to the caller keeps ownership explicit: whoever replaces the client is responsible for closing the socket first.

| Routing scenario | `link` value | `wsLink` in result | Subscription behavior |
| --- | --- | --- | --- |
| `subscriptions: true`, `wsEndpoint` set | `Link.split(...)` | non-null | Routed to WebSocket |
| `subscriptions: true`, `wsEndpoint` null | `httpLink` | `null` | Falls back to HTTP |
| `subscriptions: false` (endpoint set or not) | `httpLink` | `null` | Falls back to HTTP |

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L47-L53), [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L76-L90)

## How the Factory Is Consumed

Two call sites consume the factory, and neither manipulates links directly. `GraphQLClientProvider` holds a `const GraphQLClientFactory()` instance and invokes `build` lazily on first access to its `client` getter, caching both the client and the socket so disposal can close the socket and force a rebuild; its full lifecycle is covered in [Lazy Client Lifecycle and Dependency Injection Provider](7-lazy-client-lifecycle-and-dependency-injection-provider). Separately, `DiGenerator` emits a `configureGraphqlDi()` function that registers `GraphQLClientProvider.instance.client` as a `registerSingleton<GraphQLClient>` closure, so the container resolves the same lazily built instance that datasources receive as their `_client` constructor argument.

Sources: [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L19-L48), [di_generator.dart](lib/src/di_generator.dart#L41-L59)

The `graphql_plus` dependency (`^5.3.0`) is what supplies `HttpLink`, `WebSocketLink`, `Link.split`, and `GraphQLClient` — this package deliberately depends on the fork rather than stock `graphql`, a choice rooted in query-timeout hardening documented in [Query Timeout Hardening and the graphql_plus Fork](9-query-timeout-hardening-and-the-graphql_plus-fork). The public surface is re-exported from the package barrel, so consumers import `GraphQLClientConfig`, `GraphQLClientFactory`, and `GraphQLClientBuildResult` from a single entry point.

Sources: [pubspec.yaml](pubspec.yaml#L11-L19), [zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L9-L11)

## Verification and Continuation

The factory's routing logic is covered indirectly rather than through a dedicated link-level test: `graphql_client_test.dart` asserts configuration parsing, defaults, and the provider's lazy-build identity, while golden tests assert that generated DI code references `GraphQLClientProvider` and imports the `graphql_plus` fork. There is no test that constructs a subscription request and asserts which link handled it — a gap worth noting if you plan to extend routing (for example, per-operation header injection or a retry link).

Sources: [graphql_client_test.dart](test/graphql_client_test.dart#L40-L85), [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L76-L89)

From here, continue to [Lazy Client Lifecycle and Dependency Injection Provider](7-lazy-client-lifecycle-and-dependency-injection-provider) for the initialization and disposal contract that wraps this factory, then [Resilient Subscription Streams and SignalResult Adaptation](8-resilient-subscription-streams-and-signalresult-adaptation) to see what happens to the subscription branch after `Link.split` delivers it to the WebSocket link.