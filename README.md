# zuraffa_graphql

A lean GraphQL **protocol driver** for [Zuraffa](https://zuraffa.com) v8: typed
operations, HTTP and WebSocket transports, an interceptor chain and a sync
transport, all built on the `zuraffa_core` kernel.

It is a Layer 1.5 package: a small, hand-written runtime driver. Schema
introspection, SDL parsing and code generation live in `zuraffa_codegen`,
which generates downstream GraphQL SDKs; this package only speaks the wire
protocol.

## Features

- **Typed operations** - `GraphqlOperation<TVariables, TData>` carries a
  pre-printed document (no runtime `gql()` AST parsing), an optional variable
  encoder and a boundary-safe data decoder (`ZorphyBoundaryResult`).
- **HTTP transport** - `HttpGraphqlTransport`: cancellable in flight
  (`ZfaContext` cancellation and deadline), keeps response headers, status and
  extensions, supports Automatic Persisted Queries and GraphQL multipart
  uploads.
- **WebSocket transport** - `WsGraphqlTransport`: the
  `graphql-transport-ws` protocol (`connection_init`/`ack`, `ping`/`pong`,
  subscriptions), reconnect with `ZfaClock` backoff and active-subscription
  re-subscribe, and a clean `complete` frame when a subscription is cancelled.
- **Interceptor chain** - `GraphqlInterceptor` layers are `zuraffa_core`
  `ZfaMiddleware`s, so kernel layers (`RetryMiddleware`,
  `TelemetryMiddleware`, and `CircuitBreakerMiddleware` once published)
  compose with auth-token rotation, dynamic headers, idempotent-only retry and
  telemetry.
- **Typed failures** - every HTTP/GraphQL error maps onto the kernel
  `AppFailure` union (`UnauthenticatedFailure`, `PolicyDeniedFailure`,
  `RateLimitFailure`, `NetworkFailure`, ...).
- **Sync** - `GraphqlSyncTransport` implements `ZfaSyncTransport` over a
  typed pull/push operation pair.
- **Testing** - `package:zuraffa_graphql/testing.dart` ships
  `FakeGraphqlPort` and `RecordingGraphqlPort`.

## Install

```bash
dart pub add zuraffa_graphql
```

## Usage

```dart
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

const productById = GraphqlOperation<Map<String, Object?>, Map<String, Object?>>(
  document: r'query Product($id: ID!) { product(id: $id) { id name } }',
  operationName: 'Product',
  decodeData: BoundaryOk, // or a generated boundary decoder
);

final client = GraphqlClient(
  transport: HttpGraphqlTransport(
    endpoint: Uri.parse('https://api.example.com/graphql'),
  ),
  interceptors: [
    AuthTokenInterceptor(token: () async => await session.accessToken()),
    IdempotentRetryInterceptor(),
  ],
);

final result = await client.execute(
  productById,
  variables: {'id': 'p1'},
  context: ZfaContext.root(),
);
result.fold(
  (envelope) => print(envelope.data),
  (failure) => print(failure.message),
);
```

A subscription runs on the WebSocket transport:

```dart
final ws = WsGraphqlTransport(
  endpoint: Uri.parse('wss://api.example.com/graphql'),
);
final client = GraphqlClient(transport: ws);
await for (final event in client.subscribe(ticker, context: ZfaContext.root())) {
  // every event is a Result<GraphqlResponseEnvelope<T>, AppFailure>
}
```

## Dependencies

Runtime: `zuraffa_core`, `zorphy_annotation`, `http`, `web_socket_channel`,
`meta`. No build-time package: plain `dart pub get`, `dart analyze` and
`dart test` work without code generation.

## Development

```bash
dart pub get
dart format --set-exit-if-changed lib test scripts
dart analyze --fatal-infos
./scripts/coverage_gate.sh     # tests + 100% line coverage gate
./scripts/mutation_gate.sh     # 100% mutation gate (shardable)
./scripts/security_check.sh   # static security checks
dart run scripts/api_snapshot.dart --check   # public API snapshot
```

CI runs the same scripts; see `.github/workflows/ci.yml`.

## Links

- [Repository](https://github.com/arrrrny/zuraffa_graphql)
- [Issue tracker](https://github.com/arrrrny/zuraffa_graphql/issues)
- [Zuraffa](https://zuraffa.com) · [zuraffa_core on pub.dev](https://pub.dev/packages/zuraffa_core)
