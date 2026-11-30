`GraphQLClientProvider` is the single owner of the runtime `GraphQLClient` in a generated Zuraffa GraphQL slice. It exists to solve one specific tension: generated code and the DI container must be able to *reference* a client long before any network resource is *allocated*. The provider resolves that tension with a three-slot state machine that separates configuration from construction, and with a memoized getter that turns first access into the build trigger. This page documents that lifecycle contract, the disposal and rebuild semantics that surround it, and the exact code `DiGenerator` emits to bridge the provider into `ZuraffaContainer`. Link assembly itself is covered in [Client Factory and HTTP/WebSocket Link Routing](6-client-factory-and-http-websocket-link-routing); subscription resilience is covered in [Resilient Subscription Streams and SignalResult Adaptation](8-resilient-subscription-streams-and-signalresult-adaptation).

Sources: [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L5-L22), [zuraffa_graphql.dart](lib/zuraffa_graphql.dart#L9-L11)

## The Provider as a Three-Slot State Machine

The provider is not a lazy singleton in the construction sense — the `GraphQLClientProvider` object itself is created eagerly as a `static final` with a private constructor. What is lazy is everything *inside* it. Three mutable slots plus one immutable collaborator define the entire state space: `_config` holds the declarative input, `_client` holds the memoized product, `_wsLink` holds the socket that must be closed independently, and `_factory` is a `const GraphQLClientFactory()` that never changes. Every public member of the class is a transition over exactly these slots, which is why the lifecycle is fully analyzable from a single 62-line file.

| Slot | Type | Written by | Meaning when non-null |
| --- | --- | --- | --- |
| `_config` | `GraphQLClientConfig?` | `initialize` | Provider is initialized; build inputs are known |
| `_client` | `GraphQLClient?` | `client` getter | Build has happened; instance is memoized |
| `_wsLink` | `WebSocketLink?` | `client` getter | A live socket exists and is owned by the provider |
| `_factory` | `GraphQLClientFactory` | constructor initializer | Immutable build strategy (`const`) |

Sources: [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L15-L22)

```mermaid
stateDiagram-v2
    [*] --> Uninitialized: GraphQLClientProvider.instance
    Uninitialized --> Configured: initialize(config)
    Configured --> Built: client (first read)
    Built --> Built: client (memoized read)
    Configured --> Configured: dispose()
    Built --> Configured: dispose()
    Built --> Configured: initialize(newConfig)
    Configured --> Built: client (rebuild)
    Uninitialized --> Uninitialized: client -> StateError
```

The diagram makes the asymmetry explicit: `dispose()` returns the provider to `Configured`, never to `Uninitialized`, because `_disposeCurrentClient()` clears only `_client` and `_wsLink` while leaving `_config` intact. There is no API that un-initializes the provider, so once `initialize` has been called the `StateError` branch becomes permanently unreachable for the lifetime of the isolate.

Sources: [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L24-L60)

## The Lazy Build Path

The `client` getter is the only place a `GraphQLClient` is ever constructed, and it is deliberately synchronous. It first guards on `_config == null` and throws a `StateError` whose message names the remedy, then checks `_client == null` and, only in that case, calls `_factory.build(_config!)`, storing both returned fields — `result.client` into `_client` and `result.wsLink` into `_wsLink`. Because Dart executes a single isolate without preemptive threads and the getter contains no `await`, the check-then-build sequence is atomic with respect to other Dart code; no lock, mutex, or `Future`-based initialization guard is required or present.

```dart
GraphQLClient get client {
  if (_config == null) {
    throw StateError(
      'GraphQLClientProvider not initialized. '
      'Call initialize() with GraphQLClientConfig before accessing client.',
    );
  }
  if (_client == null) {
    final result = _factory.build(_config!);
    _client = result.client;
    _wsLink = result.wsLink;
  }
  return _client!;
}
```

Sources: [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L34-L48)

The identity guarantee that follows from this shape is the property downstream code actually depends on: repeated reads return the *same* instance, not merely an equivalent one. The test suite pins this with `identical(client1, client2)`, which is a stronger assertion than field equality and would fail if the getter rebuilt on every access.

Sources: [graphql_client_test.dart](lib/src/client/graphql_client_test.dart#L58-L67)

```mermaid
sequenceDiagram
    participant Caller
    participant Provider as GraphQLClientProvider
    participant Factory as GraphQLClientFactory

    Caller->>Provider: client
    alt _config == null
        Provider-->>Caller: throw StateError
    else _client != null
        Provider-->>Caller: memoized _client
    else first access
        Provider->>Factory: build(_config!)
        Factory-->>Provider: GraphQLClientBuildResult(client, wsLink)
        Note over Provider: _client = result.client<br/>_wsLink = result.wsLink
        Provider-->>Caller: new GraphQLClient
    end
```

## Initialize, Dispose, and the Rebuild Contract

`initialize(config)` is a **hard reset**, not an adoption. It calls `_disposeCurrentClient()` *before* storing the new configuration, which means any socket created under a previous configuration is closed first and the new configuration cannot inherit stale resources. It then assigns `_config` and explicitly sets `_client = null` — redundant given that `_disposeCurrentClient()` already nulled it, but it documents intent at the transition site. The ordering has an operational consequence worth internalizing: `initialize` does not drain in-flight operations, it invalidates them, so it belongs at process startup or at an explicit, coordinated reconfiguration boundary rather than inside a request path.

| Call | `_config` | `_client` | `_wsLink` | Resulting state |
| --- | --- | --- | --- | --- |
| `client` (before any `initialize`) | `null` | `null` | `null` | throws `StateError` |
| `initialize(c)` | `c` | `null` | `null` | `Configured`, `isInitialized == true` |
| `client` (first read) | `c` | built | built or `null` | `Built` |
| `client` (subsequent reads) | `c` | unchanged | unchanged | `Built`, identical instance |
| `dispose()` | `c` (retained) | `null` | `null` (socket closed) | `Configured`, `isInitialized` still `true` |
| `initialize(c2)` while `Built` | `c2` | `null` | `null` (old socket closed) | `Configured` under new config |

Sources: [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L24-L60), [graphql_client_test.dart](lib/src/client/graphql_client_test.dart#L69-L83)

The retained `_config` after `dispose()` is the subtle part. `isInitialized` is defined as `_config != null`, so it reports `true` even when no client exists, and the next `client` read silently rebuilds from the retained configuration. This is what makes `dispose()` a *cache eviction* rather than a *shutdown*: the provider forgets the expensive product but remembers the recipe. The rebuild test exercises exactly this by disposing, re-initializing with a different endpoint, and asserting the two clients are not identical.

Sources: [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L31-L32), [graphql_client_test.dart](lib/src/client/graphql_client_test.dart#L69-L83)

## Ownership of the WebSocketLink

`GraphQLClient` in `graphql_plus` exposes no disposal contract, but `WebSocketLink` holds a live socket that does. The factory therefore returns a `GraphQLClientBuildResult` pairing the client with a nullable `wsLink` instead of hiding the socket inside the client, and the provider is the layer that accepts ownership: it stores the link on first build and is the only code in the package that calls `dispose()` on it. `_disposeCurrentClient()` performs the close-then-null sequence in one place, and both `dispose()` and `initialize()` route through it, so there is exactly one teardown path regardless of which transition triggered it.

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L47-L53), [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L50-L60)

Two consequences follow. First, when subscriptions are disabled or `wsEndpoint` is null, `result.wsLink` is `null` and the teardown path degrades to a plain `_client = null` — the same code handles both configurations without branching. Second, the provider implements no invalidation notification: a consumer that already holds a resolved `GraphQLClient` reference keeps that reference after `dispose()` or `initialize()`, because the provider has no callback, event stream, or generation counter to announce the swap. Reconfiguration is therefore only fully observed by consumers that resolve through the container on each use.

Sources: [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L76-L90), [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L55-L60)

## The DI Bridge: What `configureGraphqlDi()` Emits

`DiGenerator` closes the gap between the provider and the container by emitting a single top-level `configureGraphqlDi()` function into `graphql_di.dart`. Its first statement registers the client as a singleton whose factory is a closure returning `GraphQLClientProvider.instance.client` — the closure is the critical detail, because it defers the getter invocation from *registration* time to *resolution* time. The generated module imports `package:zuraffa/zuraffa.dart` for `ZuraffaContainer` and `package:graphql_plus/graphql_plus.dart` for `GraphQLClient`, the fork rather than stock `graphql`.

```dart
// Emitted shape (abridged from DiGenerator output)
import 'package:zuraffa/zuraffa.dart';
import 'package:graphql_plus/graphql_plus.dart';

void configureGraphqlDi() {
  ZuraffaContainer.instance.registerSingleton<GraphQLClient>(
    () => GraphQLClientProvider.instance.client,
  );
  // ...one register call per generated datasource / repository pair
}
```

Sources: [di_generator.dart](lib/src/di_generator.dart#L17-L59), [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L5-L12)

After the client, the generator emits two registrations per `DiRegistration`: the datasource as `$<Name>Datasource` resolved with `ZuraffaContainer.instance.resolve<GraphQLClient>()`, and the repository as `<Name>Repository` backed by `<Name>RepositoryImpl` resolved with `resolve<$<Name>Datasource>()()`. The dependency chain is thus container-mediated end to end — repository to datasource to client to provider — and no generated class ever touches the provider directly.

| Registration | Type key | Factory resolves | Scope source |
| --- | --- | --- | --- |
| Client | `GraphQLClient` | `GraphQLClientProvider.instance.client` | always `registerSingleton` |
| Datasource | `$<Name>Datasource` | `resolve<GraphQLClient>()` | `DiRegistration.scope` |
| Repository | `<Name>Repository` | `resolve<$<Name>Datasource>()` | `DiRegistration.scope` |

Sources: [di_generator.dart](lib/src/di_generator.dart#L61-L112), [di_generator.dart](lib/src/di_generator.dart#L145-L153)

Note the scope asymmetry in that table: the client registration is hard-coded to `registerSingleton` regardless of the requested `DiScope`, while datasources and repositories follow `DiRegistration.scope` and may be `registerTransient`. This is coherent with the lifecycle above — a transient datasource still receives the one memoized client, so the socket is never duplicated per resolution. The generator also wraps emission in a `try`/`catch` on `FormatterException` and falls back to unformatted output, so a formatting failure degrades readability rather than breaking generation.

Sources: [di_generator.dart](lib/src/di_generator.dart#L65-L67), [di_generator.dart](lib/src/di_generator.dart#L118-L126)

```mermaid
flowchart LR
    DI["configureGraphqlDi()"] -->|registerSingleton| C["GraphQLClient"]
    C -->|closure body| P["GraphQLClientProvider.instance.client"]
    P -->|first resolution| F["GraphQLClientFactory.build"]
    DI -->|registerSingleton / registerTransient| DS["$ProductDatasource"]
    DS -->|resolve| C
    DI -->|registerSingleton / registerTransient| RP["ProductRepository"]
    RP -->|resolve| DS
```

## Ordering Guarantees and Failure Modes

Because the client registration stores a closure rather than a value, `configureGraphqlDi()` may be invoked before `GraphQLClientProvider.instance.initialize(config)` without capturing an invalid client — the getter is evaluated by the container when the singleton is first resolved. The hard requirement is therefore not "initialize before register" but "initialize before first resolve". Violating it surfaces as the `StateError` from the getter, propagated through the container's resolution path, with a message that names the fix.

| Symptom | Root cause in the lifecycle | Fix |
| --- | --- | --- |
| `StateError: GraphQLClientProvider not initialized` | `client` read while `_config == null` | Call `initialize(config)` before the first resolve |
| Config change appears to have no effect | `_client` memoized; `initialize` not re-called | Call `initialize(newConfig)` to force a rebuild |
| `isInitialized == true` but no client exists | `dispose()` retains `_config` by design | Expected; next `client` read rebuilds |
| Socket leak after reconfiguration | Only `_wsLink` is disposed; external refs are not tracked | Re-resolve through the container after `initialize` |
| Two different clients observed in one run | A consumer cached a pre-`dispose()` reference | Resolve per use, or reconfigure only at startup |

Sources: [graphql_client_provider.dart](lib/src/client/graphql_client_provider.dart#L34-L60), [di_generator.dart](lib/src/di_generator.dart#L41-L59)

## What the Tests Pin

The provider's contract is verified by four focused cases in `graphql_client_test.dart`, all inside a group whose `tearDown` calls `dispose()` so no socket survives between tests. The assertions map one-to-one onto the transitions in the state diagram, which makes the lifecycle regression-resistant rather than incidentally covered.

| Test | Transition verified | Assertion style |
| --- | --- | --- |
| `throws when not initialized` | `Uninitialized` → `StateError` | `throwsA(isA<StateError>())` |
| `initializes with config` | `Uninitialized` → `Configured` | `isInitialized == true` |
| `lazily builds client on first access` | `Configured` → `Built`, memoized | `identical(client1, client2)` |
| `dispose rebuilds on next access` | `Built` → `Configured` → `Built` | `identical(...) == false` |

Sources: [graphql_client_test.dart](lib/src/client/graphql_client_test.dart#L40-L84)

The generated bridge is verified separately at the golden-test level: `track_3_3_golden_test.dart` asserts the emitted code contains `configureGraphqlDi`, `GraphQLClientProvider`, `GraphQLClient`, `ZuraffaContainer.instance`, and the `graphql_plus` import, while `golden_test.dart` asserts the orchestrator writes a `graphql_di.dart` referencing `configureGraphqlDi` and `ZuraffaContainer`. Neither suite instantiates a container, so the provider's runtime semantics and the generator's textual output are validated independently.

Sources: [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L76-L89), [golden_test.dart](test/golden_test.dart#L126-L131)

## Where to Go Next

With the lifecycle and the DI bridge understood, the natural next step is [Resilient Subscription Streams and SignalResult Adaptation](8-resilient-subscription-streams-and-signalresult-adaptation), which consumes the memoized client and adds retry semantics on top of its subscription stream. For the socket-routing decisions that the provider merely stores, return to [Client Factory and HTTP/WebSocket Link Routing](6-client-factory-and-http-websocket-link-routing). To see how the `configureGraphqlDi()` file is produced end to end alongside datasources and repositories, continue to [Dependency Injection Registration Generation](13-dependency-injection-registration-generation) and [The Full-Stack Slice Generation Pipeline](10-the-full-stack-slice-generation-pipeline).