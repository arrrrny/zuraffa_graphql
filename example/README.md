# zuraffa_graphql Example

Self-verifying, completely offline runnable example covering 100% of the public
API surface of `zuraffa_graphql` across both barrels:

- `package:zuraffa_graphql/zuraffa_graphql.dart` (`REQ-01` through `REQ-07`)
- `package:zuraffa_graphql/testing.dart` (`REQ-08`)

## Setup & Codegen

The example uses a local `path: ../` dependency on `zuraffa_graphql` and a
real generated Zorphy entity (`CatalogItem`) in `lib/src/models/catalog_item/`
created with `zorphy` CLI and `build_runner`:

```bash
cd example
dart pub get

# Optional: regenerate CatalogItem with the example's resolved zorphy version
# (prefer `dart run zorphy:zorphy_cli` over a globally activated binary)
dart run build_runner build
```

## Run & Verify

```bash
cd example
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart run
```

All HTTP, APQ, multipart upload, and `graphql-transport-ws` WebSocket traffic
runs against ephemeral loopback `HttpServer.bind(InternetAddress.loopbackIPv4, 0)`
servers with deterministic `ZfaVirtualClock` / `ZfaContext` cancellation tokens
and in-memory fakes. Expected output ends with `ALL CHECKS PASSED` (exit code `0`).

## Feature × Public Surface × Assertion Matrix

| ID | Feature Area | Public Surface | Core Assertions |
| -- | ------------ | -------------- | --------------- |
| `REQ-01` | Operations & Wire Models | `GraphqlOperationKind`, `GraphqlOperation`, `GraphqlError`, `GraphqlSourceLocation`, `GraphqlRequest`, `GraphqlResponseEnvelope`, `GraphqlWireResponse`, `GraphqlUpload` | Variable encoding & `ArgumentError` guard, `isIdempotent` override, lossless strict `toWire()`/`fromWire()` round-trips for all 5 Zorphy wire archetypes, nullable `copyWith` clearing, lens access, `BoundaryErr` on malformed error payloads, `GraphqlResponseEnvelope.cast<T>()` |
| `REQ-02` | HTTP Transport & Failure Mapping | `GraphqlTransport`, `HttpGraphqlTransport`, `GraphqlFailureMapper` | Loopback POST preserving `data`/`extensions`/status/headers, partial response retention, HTTP 401/403/404/408/409/429/500/400 and GraphQL code mapping to `AppFailure`, `retryAfter` parsing, malformed/non-object JSON and socket reset mapping, pre-cancelled/mid-flight cancel & deadline abort, `subscribe` rejection, idempotent `close()` |
| `REQ-03` | APQ & Multipart Upload | `GraphqlPersistedQuery`, `GraphqlUpload`, `HttpGraphqlTransport` | FIPS 180-4 SHA-256 vector, hash-first APQ + `PERSISTED_QUERY_NOT_FOUND` (HTTP 200 & 400) / `PERSISTED_QUERY_NOT_SUPPORTED` retry, single-round-trip cache hit, RFC multipart `operations`/`map`/file parts for top-level and nested list paths |
| `REQ-04` | WebSocket Transport | `GraphqlWebSocket`, `WebSocketChannelGraphqlSocket`, `GraphqlWebSocketConnector`, `WsGraphqlTransport` | Loopback `graphql-transport-ws` upgrade, `connection_init`/`connection_ack`, `ping`/`pong`, unary `send`, subscription `next`/`error` mapping, reconnect + `connectionParamsProvider` rotation + re-subscribe, cancel `complete` frame, zero active subscriptions after `close()`, custom in-memory `GraphqlWebSocket` seam with `ZfaVirtualClock` |
| `REQ-05` | Interceptor Chain | `GraphqlInterceptor`, `AuthTokenInterceptor`, `HeaderInterceptor`, `IdempotentRetryInterceptor`, `GraphqlTelemetryEvent`, `GraphqlTelemetrySink`, `TelemetryInterceptor`, `GraphqlInterceptorChain` | Outermost-first order, dynamic header & bearer injection, null/empty token handling, `onUnauthenticated` renewal retry, transient retry for queries only, mutations & non-retryable failures never retried, telemetry `start`/`success`/`failure` events |
| `REQ-06` | Client, Port & Module | `GraphqlClient`, `GraphqlPort`, `GraphqlModule` | `GraphqlModule` `id`/`dependsOn`/`start()`/idempotent `stop()`/`closeTransportOnStop`, `GraphqlClient.execute` decoding `CatalogItem` and forwarding `ZfaContext`, `GraphqlClient.subscribe` running request-shaping (`shape`) phase |
| `REQ-07` | Sync Transport | `GraphqlSyncPushVariables`, `GraphqlSyncTransport` | Typed pull/push using generated `CatalogItem` (`ZorphyEntityBase<String>`) & `CatalogItemPatch` (`ZorphyPatch<CatalogItem>`), cursor pass-through, empty batch push, server `ConflictFailure` propagation |
| `REQ-08` | Testing Harness | `GraphqlCall`, `FakeGraphqlPort`, `RecordingGraphqlPort` | Scripted unary/stream responses, scripted `AppFailure`, measurable `delay`, `executedDocuments`/`subscribedDocuments`, exact `GraphqlCall` metadata and encoded variables |

## Known Gaps & Workarounds

None. All `REQ-01..REQ-08` requirements and battle-test probes passed with zero
workarounds against `zuraffa_graphql 8.0.0-dev.66`.

> **Environment note**: If a machine has an older global `zorphy` activation
> (e.g., `3.3.3`, which emits `part '*.g.dart'`), prefer running
> `dart run zorphy:zorphy_cli` inside `example/` so the CLI matches the resolved
> `zorphy` package version (`part '*.zorphy.dart'`).
