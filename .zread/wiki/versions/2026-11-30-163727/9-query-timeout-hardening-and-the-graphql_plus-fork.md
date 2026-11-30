This page explains the single most consequential dependency decision in `zuraffa_graphql`: the deliberate replacement of the stock `graphql` client runtime with the **`graphql_plus` fork**. It targets advanced developers who need to understand *why* a forked network stack exists at all, *what* defect in the upstream `QueryManager` it neutralizes, *how* the package enforces the fork across both hand-written and generated code, and *what* the exit plan is. The client factory and link routing that consume this runtime are covered in [Client Factory and HTTP/WebSocket Link Routing](6-client-factory-and-http-websocket-link-routing), the lazy provider lifecycle in [Lazy Client Lifecycle and Dependency Injection Provider](7-lazy-client-lifecycle-and-dependency-injection-provider), and the subscription resilience that depends on the fork's completion semantics in [Resilient Subscription Streams and SignalResult Adaptation](8-resilient-subscription-streams-and-signalresult-adaptation).

Sources: [pubspec.yaml](pubspec.yaml#L11-L19) [CHANGELOG.md](CHANGELOG.md#L13-L17)

## The Failure Mode: QueryManager Double-Completion

The entire fork exists to fix one class of bug: a **double-completion of the query `Completer`** when a `Stream.timeout` fires and a response arrives *after* the timeout has already settled the query. The mechanism is subtle and worth stating precisely, because it is the root cause behind the `zuraffa_vendure` #4/#8 "timeout-storm" family. Dart's `Stream.timeout` forwards a `TimeoutException` to the stream's `onError` handler **without cancelling the underlying source subscription**. That means the source stream stays live, and any response that arrives after the timeout is still delivered to the listener. Stock `graphql` 5.2.4 completed its query completer from `onData` **unguarded**, so the late response attempted to complete an already-settled future. That threw `Bad state: Future already completed` from inside an async callback — an unhandled error that takes the whole application down rather than merely failing one query.

The sequence below traces the exact interleaving that the fork must survive. The timeout settles the query first; the late response then arrives on a still-open subscription and must be absorbed as a no-op rather than re-completing the future.

```mermaid
sequenceDiagram
    participant App
    participant QM as QueryManager
    participant Src as Source Stream
    participant C as Completer

    App->>QM: query(document)
    QM->>Src: listen(onData, onError)
    Note over QM,C: timeout fires first
    Src-->>QM: (nothing yet)
    QM->>C: complete(TimeoutException)
    QM-->>App: QueryResult(exception)
    Note over Src: response arrives LATE
    Src-->>QM: onData(response)
    rect rgb(255, 235, 235)
    Note over QM,C: stock graphql: C.complete() again
    C--xApp: Bad state: Future already completed
    end
```

Sources: [query_timeout_regression_test.dart](test/query_timeout_regression_test.dart#L6-L16)

## Why a Fork: graphql_plus vs. Stock graphql

The package takes its **entire network stack** — `GraphQLClient`, `HttpLink`, `WebSocketLink`, `Link.split`, `GraphQLCache`, and the `QueryManager` — from `graphql_plus` rather than stock `graphql`. The migration was a near-mechanical swap because the fork preserves the identical export barrel and `lib/src` layout: `package:graphql/client.dart` becomes `package:graphql_plus/graphql_plus.dart`, and import surface plus generated-code semantics are unchanged. The table below contrasts the two runtimes along the dimensions that matter for this package.

| Dimension | Stock `graphql` 5.2.4 | `graphql_plus` ^5.3.0 (fork) |
|---|---|---|
| Query completer on late response | Unguarded `onData` completion → `Bad state` crash | **Guarded settle** — late completion is a no-op |
| Source subscription on timeout | Left live; late data still delivered | **Cancelled** on timeout |
| Empty-stream handling | Throws on `.first`/`.single` | **`No element`** surfaced cleanly |
| Export barrel / `lib/src` layout | Reference | Identical (drop-in) |
| Publisher | Verified upstream | Temporary, currently unverified uploader |
| Provenance in this repo | Replaced at 7.4.2 | Adopted 7.4.2 (^5.2.6), raised to ^5.3.0 at 7.6.0 |

Sources: [CHANGELOG.md](CHANGELOG.md#L13-L17) [pubspec.yaml](pubspec.yaml#L15) [pubspec.lock](pubspec.lock#L268-L274)

## The Three Hardening Guarantees

The fork's value is not a single patch but a trio of coordinated behaviors that together make the timeout path safe. First, the **guarded settle**: the completer is only completed if it is not already settled, so a late `onData` cannot re-complete it. Second, **subscription cancellation**: on timeout the source subscription is cancelled, so no further data is delivered at all — this is the belt-and-suspenders complement to the guard. Third, **`No element` on empty streams**: operations that would otherwise throw an opaque state error on an empty stream now surface a deterministic failure. The regression suite exercises the first two guarantees directly; the third is recorded in the changelog as part of the same hardening bundle.

Sources: [CHANGELOG.md](CHANGELOG.md#L15) [query_timeout_regression_test.dart](test/query_timeout_regression_test.dart#L6-L16)

## Regression Coverage

Two tests in `query_timeout_regression_test.dart` pin the fork's behavior so a future dependency bump cannot silently reintroduce the crash. Both build a client whose link delays its response and then configure `queryRequestTimeout` shorter than that delay, forcing the timeout to win the race. The **first test** asserts the query reports a `TimeoutException` and then waits 400 ms — past the 200 ms delayed response — to prove the late response is swallowed rather than completing the already-settled future. The **second test** proves the client remains usable after a timeout: a slow client times out, then a fresh fast client answers a query normally with real data. Together they convert the abstract "double-completion" hazard into an executable contract.

```mermaid
flowchart TD
    A[Build client: responseDelay 200ms] --> B[queryRequestTimeout 20ms]
    B --> C[await client.query noCache]
    C --> D{result.hasException?}
    D -->|true| E[exception contains TimeoutException]
    E --> F[await 400ms — past late response]
    F --> G[Late response swallowed: no crash]
    G --> H[Second test: fresh fast client]
    H --> I[query succeeds with data]
```

Sources: [query_timeout_regression_test.dart](test/query_timeout_regression_test.dart#L44-L91)

## Import-Surface Migration and Generator Enforcement

Because the fork is a drop-in replacement, the migration touched imports rather than logic — but the package goes further than hand-written imports: it **enforces the fork at the code-generation layer** so that generated datasources and DI modules can never drift back to stock `graphql`. The `DatasourceGenerator` emits `package:graphql_plus/graphql_plus.dart` with a `show` clause limited to `GraphQLClient`, `QueryOptions`, `MutationOptions`, `SubscriptionOptions`, and `WatchQueryOptions`; the `DiGenerator` emits the same fork import for the DI module. The golden tests then assert both generators produce that exact import string, closing the loop between generator intent and emitted output.

| Emitter | Location | Emitted import | Verified by |
|---|---|---|---|
| `DatasourceGenerator` | `datasource_generator.dart` | `package:graphql_plus/graphql_plus.dart` (with `show`) | `track_3_3_golden_test.dart` |
| `DiGenerator` | `di_generator.dart` | `package:graphql_plus/graphql_plus.dart` | `track_3_3_golden_test.dart` |
| Hand-written client runtime | factory / provider / subscription stream | `package:graphql_plus/graphql_plus.dart` | analyzer + regression test |

Sources: [datasource_generator.dart](lib/src/datasource_generator.dart#L79-L92) [di_generator.dart](lib/src/di_generator.dart#L17-L22) [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L42-L46) [track_3_3_golden_test.dart](test/track_3_3_golden_test.dart#L76-L89)

## Runtime Interaction: the onDone Backoff

The fork's completion semantics ripple into the subscription layer. Because `graphql_plus` **settles and cancels a subscription on completion**, a naive re-subscribe on `onDone` would produce a tight reconnect loop. `SubscriptionStream._createResilientStream` therefore applies the same 100 ms backoff on `onDone` that it uses on `onError`, and guards every delayed callback with `if (!controller.isClosed)`. This is a direct consequence of the fork's behavior: a client that completed streams sooner would otherwise spin. The interaction diagram below shows how the fork's completion, the resilient controller, and the `SignalResult` adapter interlock.

```mermaid
flowchart LR
    WS["graphql_plus WebSocketLink"] --> RAW["rawStream: Stream&lt;QueryResult&gt;"]
    RAW --> MAP["toResultStream: Result&lt;T, AppFailure&gt;"]
    MAP --> CTRL["StreamController (resilient)"]
    CTRL -->|onError| BO1["emit Failure + 100ms backoff"]
    CTRL -->|onDone| BO2["100ms backoff (fork settles/cancels)"]
    BO1 --> CTRL
    BO2 --> CTRL
    CTRL --> ADP["StreamToSignalResultAdapter"]
    ADP --> SIG["SignalResult&lt;T&gt; (long-lived)"]
```

Sources: [subscription_stream.dart](lib/src/client/subscription_stream.dart#L95-L121) [CHANGELOG.md](CHANGELOG.md#L15)

## Provenance, Maintenance Status, and Exit Plan

The fork is explicitly a **temporary** measure, and the package documents that status rather than hiding it. `graphql_plus` is published by an unverified uploader, and this package takes its whole network stack from it — a concentration of risk that the changelog records alongside a concrete exit plan: move back to upstream `graphql` as soon as it ships the `QueryManager` fix, and prefer a verified publisher for the fork in the interim. The version trajectory reflects active stewardship: adopted at `^5.2.6` in release 7.4.2 (commit `07227b6`, closing issue #1), then raised to `^5.3.0` in release 7.6.0 (commit `fe59a1a`). The review-fix commit `fe16c4e` added the regression test, the generator import assertions, and the `onDone` backoff together, which is why those three artifacts share a single provenance.

| Concern | Status | Evidence |
|---|---|---|
| Publisher trust | Unverified uploader — temporary | CHANGELOG 7.4.2 maintenance note |
| Exit trigger | Upstream `graphql` ships QueryManager fix | CHANGELOG 7.4.2 |
| Version adopted | ^5.2.6 → ^5.3.0 | commits `07227b6`, `fe59a1a` |
| Hardening bundle | Guarded settle + cancel + `No element` | CHANGELOG 7.4.2 |
| Enforcement | Generator + golden-test assertions | `track_3_3_golden_test.dart` |

Sources: [CHANGELOG.md](CHANGELOG.md#L13-L17) [CHANGELOG.md](CHANGELOG.md#L5-L7) [pubspec.yaml](pubspec.yaml#L15)

## Where to Go Next

Having traced the timeout hardening and the fork that delivers it, continue to [Resilient Subscription Streams and SignalResult Adaptation](8-resilient-subscription-streams-and-signalresult-adaptation) for the full reconnection loop that the fork's completion semantics make safe, or revisit [Client Factory and HTTP/WebSocket Link Routing](6-client-factory-and-http-websocket-link-routing) for how the fork's `HttpLink`, `WebSocketLink`, and `Link.split` are assembled. For how the generated datasources that import the fork are produced end to end, see [Remote Datasource Generation and SignalResult Methods](11-remote-datasource-generation-and-signalresult-methods) and [Dependency Injection Registration Generation](13-dependency-injection-registration-generation).