This page dissects the runtime bridge that turns a raw GraphQL subscription into a **long-lived, self-healing `SignalResult<T>`**. It targets advanced developers who need to understand *why* a naive `Stream` → `SignalResult` adaptation destroys subscriptions, and *how* `SubscriptionStream<T>` defeats that behavior with a manually-driven `StreamController` that never propagates terminal events. We trace the full path from the `graphql_plus` WebSocket link, through the three-tier stream surface, into the resilient reconnection loop, and finally into the code the generator emits for `watchXxx()` methods. The client factory and link routing that feed this pipeline are covered in [Client Factory and HTTP/WebSocket Link Routing](6-client-factory-and-http-websocket-link-routing), and the timeout hardening of the underlying fork in [Query Timeout Hardening and the graphql_plus Fork](9-query-timeout-hardening-and-the-graphql_plus-fork).

Sources: [subscription_stream.dart](lib/src/client/subscription_stream.dart#L1-L68), [datasource_generator.dart](lib/src/datasource_generator.dart#L141-L158)

## The Core Problem: Adapters Dispose on Terminal Events

The linchpin of this design is a behavior inherited from the `zuraffa` core's `StreamToSignalResultAdapter.adapt`. That adapter subscribes to a `Stream<Result<T, AppFailure>>` and, critically, calls `wrapper?.dispose()` inside **both** its `onError` and `onDone` callbacks. A `SignalResult` is a fine-grained, non-buffering observable meant to be listened to repeatedly; once disposed, its listeners are released and it can never emit again. For a query or mutation that completes after a single emission this is correct, but for a **subscription** — which is by definition an infinite stream of updates — the first transient WebSocket error or the first graceful server completion would permanently and silently kill the signal. The adapter's own documentation warns of exactly this: it is a "temporary migration helper" and "the returned `SignalResult` is automatically disposed when the stream completes or emits an error." `SubscriptionStream` exists to make that terminal behavior impossible to reach, so the signal survives for the entire lifetime a `watchXxx()` caller expects.

Sources: [subscription_stream.dart](lib/src/client/subscription_stream.dart#L59-L68), [zuraffa_usecase.dart](https://github.com/arrrrny/zuraffa/blob/v7.6.1/lib/src/core/usecase/zuraffa_usecase.dart#L64-L94)

## Three-Tier Stream Surface

`SubscriptionStream<T>` exposes the subscription at three progressively higher levels of abstraction, each isolating a distinct concern. The lowest tier, `rawStream`, is the unmediated `Stream<QueryResult>` produced by `client.subscribe(...)` with a `SubscriptionOptions` object built from the parsed document and variables. The middle tier, `toResultStream()`, maps each `QueryResult` into a `Result<T, AppFailure>` — converting GraphQL exceptions into `NetworkFailure`, null data into a `ServerFailure`, and parser throws into an `UnknownFailure`, while wrapping successful parses in `Success`. The top tier, `toSignalResult()`, is the only one that adds resilience, wrapping `toResultStream()` inside the reconnection controller before handing it to the adapter. This layering means the failure-classification logic is written exactly once and reused by both the resilient and non-resilient paths.

The following diagram shows how a single subscription event flows upward through the tiers, and how the resilient controller intercepts terminal events before they can reach the disposing adapter.

```mermaid
flowchart TD
    WS["graphql_plus WebSocketLink"] -->|QueryResult| RAW["rawStream\nStream&lt;QueryResult&gt;"]
    RAW --> MAP["toResultStream()\nclassify → Result&lt;T, AppFailure&gt;"]
    MAP --> CTRL{"_createResilientStream\nStreamController"}
    CTRL -->|Result value| ADAPT["StreamToSignalResultAdapter.adapt"]
    ADAPT --> SIG["SignalResult&lt;T&gt;\n(long-lived)"]
    CTRL -.->|onError: emit Failure + retry| CTRL
    CTRL -.->|onDone: retry after 100ms| CTRL
    CTRL -->|onCancel: cancel inner sub| MAP
```

| Tier | Signature | Responsibility | Terminal behavior |
|------|-----------|----------------|-------------------|
| `rawStream` | `Stream<QueryResult>` | Raw transport output from `client.subscribe` | Propagates errors/completion verbatim |
| `toResultStream()` | `Stream<Result<T, AppFailure>>` | Classify exceptions, null data, and parse errors into typed failures | Propagates errors/completion verbatim |
| `toSignalResult()` | `SignalResult<T>` | Wrap in resilient controller, then adapt | **Never terminates** — reconnects on error and done |

Sources: [subscription_stream.dart](lib/src/client/subscription_stream.dart#L30-L68), [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L76-L90)

## The Resilient Reconnection Loop

`_createResilientStream()` is the architectural heart of this page. It allocates a `StreamController<Result<T, AppFailure>>` and drives it with a local `subscribe()` closure that (re)attaches a listener to `toResultStream()`. The controller's stream is what the adapter consumes, and the design guarantees that stream **never emits a stream-level error and never completes** while the controller is open. Instead of forwarding failures through the stream's error channel — which would trigger the adapter's disposing `onError` — the `onError` handler emits the failure as an ordinary `Failure` **value** via `controller.add(...)`, then schedules a fresh `subscribe()` after a 100 ms delay. The `onDone` handler is treated identically: because `graphql_plus` settles and cancels a subscription on completion, a naive re-subscribe on done would produce a tight reconnect loop, so the same 100 ms backoff is applied. Every delayed callback is guarded by `if (!controller.isClosed)`, and `onCancel` cancels and nulls the inner subscription, ensuring no reconnect fires after the consumer walks away. The net effect is a self-healing stream whose terminal events are absorbed internally, never reaching the adapter that would otherwise dispose the signal.

| Event on source stream | Naive adapter reaction | Resilient controller reaction |
|------------------------|------------------------|-------------------------------|
| `onError(e, st)` | `emitFailure` + **dispose signal** | Emit `Failure(AppFailure.from(e, st))` as value, re-subscribe after 100 ms |
| `onDone()` | Emit `UnknownFailure` + **dispose signal** | Re-subscribe after 100 ms (guarded against tight loops) |
| Consumer cancels | Inner subscription cancelled | `onCancel` cancels inner subscription, blocks further reconnects |

Sources: [subscription_stream.dart](lib/src/client/subscription_stream.dart#L70-L121), [graphql_client_factory.dart](lib/src/client/graphql_client_factory.dart#L78-L86)

## Failure Classification and AppFailure Mapping

The `toResultStream()` mapper is the single point where transport-level anomalies become the sealed `AppFailure` hierarchy from `zuraffa` core. The mapping is deliberately coarse-grained at this layer — it does not attempt the fine-grained `NetworkFailure.from`/`ServerFailure.from` pattern matching; it uses the explicit constructors so the semantics are unambiguous. A non-null `result.exception` becomes a `NetworkFailure` carrying the exception's string form; a null `result.data` with no exception becomes a `const ServerFailure('No data in subscription')`; and any throw from the user-supplied `parser` is caught and wrapped as `UnknownFailure('Parse error: ...')`. The resilient controller's own `onError` path uses `AppFailure.from(e, st)`, the specificity-ordered factory that walks the failure types from most to least specific, so errors raised outside the mapper (for example a `TimeoutException` forwarded by `Stream.timeout`) are still classified consistently.

| Condition in `toResultStream()` | Emitted value | Failure subtype |
|---------------------------------|---------------|-----------------|
| `result.hasException` | `Failure(NetworkFailure(exception.toString()))` | `NetworkFailure` |
| `result.data == null` | `Failure(const ServerFailure('No data in subscription'))` | `ServerFailure` |
| `parser(data)` throws | `Failure(UnknownFailure('Parse error: $e'))` | `UnknownFailure` |
| Successful parse | `Success(parser(data))` | — |
| Stream-level error (resilient path) | `Failure(AppFailure.from(e, st))` | specificity-ordered factory |

Sources: [subscription_stream.dart](lib/src/client/subscription_stream.dart#L38-L57), [subscription_stream.dart](lib/src/client/subscription_stream.dart#L83-L93)

## Generated Watch and Subscription Methods

The generator surfaces this runtime through two method shapes, both returning `SignalResult<T>`. `_buildSubscriptionMethod` emits a method named after the field (camelCase) that returns `_client.subscribeTo<T>(...)` with the document constant, a `parser` extracting `data['<fieldName>']` and calling the generated `$Type.fromJson`, and the argument variables. `_buildWatchMethod` is structurally identical but names the method `watch<FieldName>` (PascalCase suffix) and prefixes a `// Live subscription` comment. When `enableSubscriptions` is false, `_buildWatchStub` is emitted instead: it prints a "subscriptions disabled" notice and returns `SignalResult.failure(const NetworkFailure('Subscriptions disabled'))` — a value, not a stub that throws — so the call site still type-checks against the same `SignalResult<T>` contract. All three variants depend on the generated datasource importing the `graphql_plus` fork rather than stock `graphql`, a guarantee asserted by the golden tests.

```mermaid
flowchart LR
    CFG["enableSubscriptions?"] -->|true| SUB["_buildSubscriptionMethod\nsubscribeXxx → subscribeTo"]
    CFG -->|true| WATCH["_buildWatchMethod\nwatchXxx → subscribeTo"]
    CFG -->|false| STUB["_buildWatchStub\nSignalResult.failure(NetworkFailure)"]
    SUB --> RT["SignalResult&lt;T&gt;"]
    WATCH --> RT
    STUB --> RT
```

| Generator method | Guard | Emitted call | Return |
|------------------|-------|--------------|--------|
| `_buildSubscriptionMethod` | `enableSubscriptions` | `_client.subscribeTo<T>(...)` | `SignalResult<T>` |
| `_buildWatchMethod` | `enableSubscriptions` | `_client.subscribeTo<T>(...)` | `SignalResult<T>` |
| `_buildWatchStub` | `!enableSubscriptions` | `SignalResult.failure(NetworkFailure('Subscriptions disabled'))` | `SignalResult<T>` |

Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L456-L570), [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L36-L74)

## The subscribeTo Extension and Consumer Contract

The public entry point that generated code calls is the `GraphQLClientSubscription` extension on `GraphQLClient`. Its `subscribeTo<T>` method is a thin convenience constructor: it instantiates a `SubscriptionStream<T>` with the client, document, parser, and variables, then immediately returns `.toSignalResult()`. This keeps generated datasources free of any resilience boilerplate — they express intent ("subscribe and give me a signal") and the runtime supplies the reconnection loop. Consumers therefore interact with a stable `SignalResult<T>` they can `listen` to, `map`, or `flatMap` over, confident that transient WebSocket drops and server-side completions will not silently terminate their subscription. Because the resilient controller guarantees the adapter never sees a terminal event, the `SignalResult` remains owned and reusable for the full lifecycle of the view that requested it, aligning with the signal-ownership model described in the core's `SignalScope` migration.

Sources: [subscription_stream.dart](lib/src/client/subscription_stream.dart#L124-L139), [datasource_generator.dart](lib/src/datasource_generator.dart#L476-L491)

## Where to Go Next

Having traced how subscriptions become resilient signals, continue to [Query Timeout Hardening and the graphql_plus Fork](9-query-timeout-hardening-and-the-graphql_plus-fork) to understand the completer-guarding and subscription-cancellation fixes in the fork that make the `onDone` reconnect path safe. For the upstream routing that decides which operations reach the WebSocket link at all, revisit [Client Factory and HTTP/WebSocket Link Routing](6-client-factory-and-http-websocket-link-routing), and for how the generated `parser` and `$Type.fromJson` are produced, see [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods).