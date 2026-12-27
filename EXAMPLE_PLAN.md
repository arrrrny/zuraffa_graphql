---
schema_version: 1
repo: arrrrny/zuraffa_graphql
layout: single-dart
primary_package: zuraffa_graphql@8.0.0-dev.66
generated_from_commit: cdd386b
existing_example_status: missing
packages:
  - name: zuraffa_graphql
    path: .
    kind: dart
    example_dir: example
    entrypoint: example/bin/zuraffa_graphql_example.dart
total_requirements: 8
---

# Example Plan — zuraffa_graphql

## 1. Package Mission, Ecosystem Role & Repo Rules

- **Mission**: A lean, hand-written GraphQL protocol driver for Zuraffa v8 providing typed pre-printed operations, cancellable HTTP and `graphql-transport-ws` WebSocket transports, an interceptor chain, failure mapping onto `AppFailure`, and a sync transport.
- **Ecosystem role**: Layer 1.5 protocol driver built over `zuraffa_core` (`^8.0.0-dev.51`) and `zorphy_annotation` (`^3.11.4`), plus `http` (`^1.7.0`), `meta` (`^1.19.0`), and `web_socket_channel` (`^3.0.3`). Schema introspection, SDL parsing, and code generation live exclusively in `zuraffa_codegen`. Downstream SDKs such as `vendure` (`zuraffa_vendure`) build on `GraphqlPort`.
- **Package & barrel inventory**:
  - Package name (`pubspec.yaml`): `zuraffa_graphql` (`8.0.0-dev.66`, Dart SDK `^3.13.0`).
  - Public barrels:
    - `lib/zuraffa_graphql.dart` (`package:zuraffa_graphql/zuraffa_graphql.dart`) — 51 total symbols (29 primary, 5 Zorphy companion parents / 22 companion symbols).
    - `lib/testing.dart` (`package:zuraffa_graphql/testing.dart`) — 3 total symbols (3 primary).
  - CLI executables: none.
- **Mandatory repo rules** (from `AGENTS.md` and `~/.agents/AGENTS.md`):
  - Zorphy/zfa CLI generation rule: never hand-write `$Entity` specs or hand-edit `*.zorphy.dart` files; generate/refresh them with `zorphy` / `build_runner`.
  - Typed failures only: HTTP, WebSocket, GraphQL error arrays, and boundary decode mismatches must map to `AppFailure` values in `Result`, never raw thrown exceptions.
  - Misfire rule: on any package or Zuraffa misfire during build/verify, stop, file an issue on the owning repo, apply a minimal isolated workaround with a link comment, and log it in Section 6.
  - Test concurrency guard: run `dart test -j 2` when verifying tests; run `scripts/local_ci.sh` or `dart analyze --fatal-infos` + `dart format --output=none --set-exit-if-changed .`.
  - Spelling rule: GitHub owner is `arrrrny` (exactly four `r`s).

## 2. Current Example Audit & Pub.dev Compliance Gap

`example/` currently holds only a 191-byte snippet `example/README.md` with zero Dart source files and no `example/pubspec.yaml`.

| Check | Current State | Required Target | Gap? |
| ----- | ------------- | --------------- | ---- |
| Example directory location | `example/` exists at package root | Pub.dev-discoverable `example/` inside `zuraffa_graphql` | No |
| `example/pubspec.yaml` | Missing | `publish_to: none` + local `path: ../` dependency | Yes |
| `example/README.md` | Stub snippet only (191 bytes) | Full feature × surface × assertion table + run commands | Yes |
| Entrypoint (`example/bin/zuraffa_graphql_example.dart`) | Missing (0 Dart files, 0 lines) | Self-verifying runnable demo exiting non-zero on failure | Yes |
| Headless verification test | Not required (pure Dart package; CLI entrypoint self-verifies) | Optional parity or `dart run` self-verifying exit code 0 | No |
| Primary API coverage | 0 / 32 primary symbols covered (`29` + `3`) | 100% of primary symbols across both barrels | Yes |

## 3. Execution & Verification Harness

Exact commands `package-example-build` must run offline and deterministically:

```bash
cd example
# 1. Resolve local path dependencies
dart pub get

# 2. Code generation (only needed if example defines its own Zorphy archetypes)
# zorphy build

# 3. Format & static analysis
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos

# 4. Run self-verifying example
dart run
```

- **Exit-code & output contract**: Prints `[PASS] REQ-XX: <title>` for each requirement, `[WORKAROUND arrrrny/<repo>#N]` or `[BLOCKED arrrrny/<repo>#N]` if an issue was filed, and ends with `ALL CHECKS PASSED` (exit 0). Any unexpected assertion failure exits non-zero.
- **Offline determinism strategy**: Bind ephemeral loopback `HttpServer.bind(InternetAddress.loopbackIPv4, 0)` servers for HTTP GraphQL, APQ, multipart upload, and `graphql-transport-ws` WebSocket upgrade traffic (upgraded with `WebSocketTransformer.upgrade`). Use deterministic `ZfaVirtualClock` / explicit `ZfaContext` cancellation tokens, in-memory `GraphqlTelemetrySink` recorders, and `package:zuraffa_graphql/testing.dart` (`FakeGraphqlPort`, `RecordingGraphqlPort`). Close all servers and sockets in `finally` blocks so the process exits cleanly with zero hanging handles.

## 4. Exhaustive Requirements Matrix

| ID | Package / Barrel | Feature Area | Public Surface | Core Assertions | Status |
| -- | ---------------- | ------------ | -------------- | --------------- | ------ |
| REQ-01 | `zuraffa_graphql` / `zuraffa_graphql.dart` | Operations & Wire Models | `GraphqlOperationKind`, `GraphqlOperation`, `GraphqlError`, `GraphqlSourceLocation`, `GraphqlRequest`, `GraphqlResponseEnvelope`, `GraphqlWireResponse`, `GraphqlUpload` | Wire round-trips, Zorphy companions (`copyWith` null-clearing, equality, lenses/fields), `decodeData` boundary validation | PENDING |
| REQ-02 | `zuraffa_graphql` / `zuraffa_graphql.dart` | HTTP Transport & Failure Mapping | `GraphqlTransport`, `HttpGraphqlTransport`, `GraphqlFailureMapper` | Loopback POST/headers/extensions round-trip, cancellation/deadline, HTTP & GraphQL errors mapped to typed `AppFailure` | PENDING |
| REQ-03 | `zuraffa_graphql` / `zuraffa_graphql.dart` | APQ & Multipart Upload | `GraphqlPersistedQuery`, `GraphqlUpload`, `HttpGraphqlTransport` | APQ hash-first + `PersistedQueryNotFound` fallback retry; RFC multipart `operations`/`map`/`0` body verification | PENDING |
| REQ-04 | `zuraffa_graphql` / `zuraffa_graphql.dart` | WebSocket Transport | `GraphqlWebSocket`, `WebSocketChannelGraphqlSocket`, `GraphqlWebSocketConnector`, `WsGraphqlTransport` | `connection_init`/`connection_ack`, `ping`/`pong`, subscription `next`/`complete`, clean cancel, reconnect & re-subscribe | PENDING |
| REQ-05 | `zuraffa_graphql` / `zuraffa_graphql.dart` | Interceptor Chain | `GraphqlInterceptor`, `AuthTokenInterceptor`, `HeaderInterceptor`, `IdempotentRetryInterceptor`, `GraphqlTelemetryEvent`, `GraphqlTelemetrySink`, `TelemetryInterceptor`, `GraphqlInterceptorChain` | Header/token injection, mutation never retried by idempotent retry, query retried on transient failure, telemetry events emitted | PENDING |
| REQ-06 | `zuraffa_graphql` / `zuraffa_graphql.dart` | Client, Port & Module | `GraphqlClient`, `GraphqlPort`, `GraphqlModule` | `GraphqlModule` start/stop lifecycle, `GraphqlClient` executing unary & stream ops through full interceptor chain | PENDING |
| REQ-07 | `zuraffa_graphql` / `zuraffa_graphql.dart` | Sync Transport | `GraphqlSyncPushVariables`, `GraphqlSyncTransport` | Typed pull/push sync round-trip over loopback/fake port, failure propagation without throwing | PENDING |
| REQ-08 | `zuraffa_graphql` / `testing.dart` | Testing Harness | `GraphqlCall`, `FakeGraphqlPort`, `RecordingGraphqlPort` | Scripted unary & stream responses, scripted `AppFailure`, delay, call recording with encoded variables & operation metadata | PENDING |

### REQ-01: Typed Operations & Wire Models with Zorphy Companion Round-Trips

- **Package & Barrel(s)**: `zuraffa_graphql` — `package:zuraffa_graphql/zuraffa_graphql.dart`
- **Target Example File(s)**: `example/bin/zuraffa_graphql_example.dart`
- **Public Surface Covered**: `GraphqlOperationKind`, `GraphqlOperation`, `GraphqlError`, `GraphqlSourceLocation`, `GraphqlRequest`, `GraphqlResponseEnvelope`, `GraphqlWireResponse`, `GraphqlUpload`
- **Scenario to Implement**: Construct query, mutation, and subscription `GraphqlOperation` instances with variable encoders and boundary decoders; round-trip `GraphqlError`, `GraphqlSourceLocation`, `GraphqlRequest`, `GraphqlWireResponse`, and `GraphqlUpload` through `toWire()` / `fromWire()`; exercise Zorphy generated companions (value equality, nullable `copyWith` clearing, patch/wire helpers) and `GraphqlResponseEnvelope.cast<T>()`.
- **Assertions Required**:
  - `GraphqlOperationKind` covers query, mutation, and subscription; `encode` returns expected variable maps.
  - All 5 Zorphy wire archetypes (`GraphqlError`, `GraphqlRequest`, `GraphqlSourceLocation`, `GraphqlUpload`, `GraphqlWireResponse`) round-trip losslessly via wire codecs and fail cleanly with boundary errors on invalid payloads.
  - Nullable fields (e.g., `operationName`, `extensions`, `path`) clear explicitly via `copyWith`.
  - `GraphqlResponseEnvelope` preserves data, errors, extensions, status code, and headers across `cast<T>()`.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Check whether any nullable field on `GraphqlRequest` or `GraphqlError` fails to clear via `copyWith(field: null)`.
  - Probe `fromWire` with malformed `locations` / `extensions` JSON to confirm boundary failure instead of `TypeError`.

### REQ-02: HTTP Transport, Cancellation, Headers & Failure Mapping

- **Package & Barrel(s)**: `zuraffa_graphql` — `package:zuraffa_graphql/zuraffa_graphql.dart`
- **Target Example File(s)**: `example/bin/zuraffa_graphql_example.dart`
- **Public Surface Covered**: `GraphqlTransport`, `HttpGraphqlTransport`, `GraphqlFailureMapper`
- **Scenario to Implement**: Spin up a loopback `HttpServer` serving valid GraphQL JSON, HTTP 401/403/429/500 responses, GraphQL `errors` arrays (including extension codes), malformed non-JSON bodies, and a delayed endpoint to test `ZfaContext` cancellation/deadline. Run requests through `HttpGraphqlTransport` implementing `GraphqlTransport` and inspect `GraphqlFailureMapper` outputs directly.
- **Assertions Required**:
  - Successful response preserves `data`, `extensions`, response status code, and custom response headers.
  - HTTP 401/403/429/500 and GraphQL errors map to typed `AppFailure` variants (`UnauthenticatedFailure`, `PolicyDeniedFailure`, `RateLimitFailure`, `NetworkFailure`, etc.) inside `Err`.
  - Cancelled or expired `ZfaContext` aborts in-flight call and returns a typed cancellation/timeout `AppFailure` rather than hanging or throwing.
  - Malformed JSON body produces a typed `AppFailure` instead of throwing `FormatException`.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Confirm `HttpGraphqlTransport` does not leak raw `SocketException` / `ClientException` when the loopback server resets a connection.
  - Probe partial GraphQL responses (`data` non-null AND `errors` non-empty) to verify envelope retention vs failure policy.

### REQ-03: Automatic Persisted Queries (APQ) & Multipart File Uploads

- **Package & Barrel(s)**: `zuraffa_graphql` — `package:zuraffa_graphql/zuraffa_graphql.dart`
- **Target Example File(s)**: `example/bin/zuraffa_graphql_example.dart`
- **Public Surface Covered**: `GraphqlPersistedQuery`, `GraphqlUpload`, `HttpGraphqlTransport`
- **Scenario to Implement**: Against the loopback `HttpServer`, execute an operation configured with `GraphqlPersistedQuery` where the server first replies `PersistedQueryNotFound` and then accepts the full query + SHA-256 hash; execute a second call hitting the server cache with hash only. Execute a mutation carrying `GraphqlUpload` bytes and assert the loopback server receives valid `multipart/form-data` with `operations`, `map`, and file part fields.
- **Assertions Required**:
  - First APQ request omits full `query` text, receives `PersistedQueryNotFound`, and automatically retries with full document + hash.
  - Cached APQ call succeeds in a single HTTP round-trip.
  - Multipart request contains valid JSON `operations` (nulling the file variable), `map` pointing to the variable path, and exact uploaded byte content + filename + content type.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Probe APQ when `PersistedQueryNotSupported` is returned vs `PersistedQueryNotFound`.
  - Verify nested/list `GraphqlUpload` variable paths map cleanly in the multipart `map` payload.

### REQ-04: WebSocket Transport (`graphql-transport-ws`), Reconnect & Re-Subscribe

- **Package & Barrel(s)**: `zuraffa_graphql` — `package:zuraffa_graphql/zuraffa_graphql.dart`
- **Target Example File(s)**: `example/bin/zuraffa_graphql_example.dart`
- **Public Surface Covered**: `GraphqlWebSocket`, `WebSocketChannelGraphqlSocket`, `GraphqlWebSocketConnector`, `WsGraphqlTransport`
- **Scenario to Implement**: Start a loopback `HttpServer` upgrading to WebSocket (`graphql-transport-ws` subprotocol). Exercise `WsGraphqlTransport` using `WebSocketChannelGraphqlSocket` and a custom `GraphqlWebSocketConnector` (plus a fake `GraphqlWebSocket` test seam) to perform `connection_init`/`connection_ack`, `ping`/`pong`, receive `next` events, cancel a subscription and verify a `complete` frame is sent, then forcibly close the socket mid-stream and assert reconnect with backoff + active-subscription re-subscribe.
- **Assertions Required**:
  - Handshake sends `connection_init` and awaits `connection_ack` before sending `subscribe`.
  - Server `ping` triggers client `pong`.
  - Multiple `next` frames decode in order as `Ok<GraphqlResponseEnvelope<T>, AppFailure>`; cancelling the Dart stream emits `complete`.
  - Dropped connection triggers reconnect and re-subscribes active subscription IDs without dropping subsequent frames.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Probe server `error` frame handling to ensure typed `AppFailure` delivery rather than silent stream hang.
  - Verify transport shutdown leaves zero open timers or dangling sockets.

### REQ-05: Interceptor Chain Composition

- **Package & Barrel(s)**: `zuraffa_graphql` — `package:zuraffa_graphql/zuraffa_graphql.dart`
- **Target Example File(s)**: `example/bin/zuraffa_graphql_example.dart`
- **Public Surface Covered**: `GraphqlInterceptor`, `AuthTokenInterceptor`, `HeaderInterceptor`, `IdempotentRetryInterceptor`, `GraphqlTelemetryEvent`, `GraphqlTelemetrySink`, `TelemetryInterceptor`, `GraphqlInterceptorChain`
- **Scenario to Implement**: Compose `GraphqlInterceptorChain` with `HeaderInterceptor`, `AuthTokenInterceptor`, `IdempotentRetryInterceptor`, and `TelemetryInterceptor` backed by an in-memory `GraphqlTelemetrySink`, plus a custom `GraphqlInterceptor`. Run: (a) a query that fails once transiently then succeeds, (b) a mutation that fails once transiently (must NOT retry), and (c) a query where the auth token rotates dynamically between calls.
- **Assertions Required**:
  - Outgoing requests carry static/dynamic headers from `HeaderInterceptor` and `Authorization: Bearer <token>` from `AuthTokenInterceptor`.
  - Query retries on transient failure and succeeds on attempt 2; mutation executes strictly once.
  - `GraphqlTelemetrySink` records `GraphqlTelemetryEvent` entries with operation name, kind, duration, and outcome/failure.
  - Interceptor execution order matches chain composition order.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Verify `AuthTokenInterceptor` handles null/empty token cleanly without stamping `Bearer null`.
  - Probe non-retryable failures (e.g., validation/auth errors) to confirm `IdempotentRetryInterceptor` does not retry them.

### REQ-06: `GraphqlClient`, `GraphqlPort` & `GraphqlModule` Lifecycle

- **Package & Barrel(s)**: `zuraffa_graphql` — `package:zuraffa_graphql/zuraffa_graphql.dart`
- **Target Example File(s)**: `example/bin/zuraffa_graphql_example.dart`
- **Public Surface Covered**: `GraphqlClient`, `GraphqlPort`, `GraphqlModule`
- **Scenario to Implement**: Instantiate `GraphqlClient` (implementing `GraphqlPort`) wired to the loopback HTTP/WS transports and interceptor chain; also configure, `start()`, use, and `stop()` `GraphqlModule` with `ZfaContext.root()`.
- **Assertions Required**:
  - `GraphqlClient.execute` and `GraphqlClient.subscribe` satisfy the `GraphqlPort` interface and run through the interceptor chain.
  - `GraphqlModule` lifecycle completes `start()` and idempotent `stop()` cleanly returning `Ok`, releasing transport resources.
  - Operations run with a typed variable encoder and `ZorphyBoundaryResult` decoder return strongly typed `TData`.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Probe calling `stop()` twice on `GraphqlModule` to confirm idempotency.
  - Confirm `GraphqlClient` forwards `ZfaContext` through interceptors down to the transport.

### REQ-07: Sync Pull/Push Transport

- **Package & Barrel(s)**: `zuraffa_graphql` — `package:zuraffa_graphql/zuraffa_graphql.dart`
- **Target Example File(s)**: `example/bin/zuraffa_graphql_example.dart`
- **Public Surface Covered**: `GraphqlSyncPushVariables`, `GraphqlSyncTransport`
- **Scenario to Implement**: Construct a `GraphqlSyncTransport` wrapping typed pull and push `GraphqlOperation`s over a loopback/recording `GraphqlPort`. Execute a pull with cursor/checkpoint and a push carrying mutation batch items via `GraphqlSyncPushVariables`; simulate a server failure on push and verify typed `AppFailure` propagation.
- **Assertions Required**:
  - Pull sends expected variables and returns decoded records + next cursor.
  - Push wraps outbound changes inside `GraphqlSyncPushVariables` and returns server acknowledgements/conflicts.
  - Server error on push surfaces as `Err(AppFailure)` without throwing or corrupting cursor state.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Probe empty batch push to confirm no invalid GraphQL payload is emitted.

### REQ-08: Testing Harness Fakes & Call Recording

- **Package & Barrel(s)**: `zuraffa_graphql` — `package:zuraffa_graphql/testing.dart`
- **Target Example File(s)**: `example/bin/zuraffa_graphql_example.dart`
- **Public Surface Covered**: `GraphqlCall`, `FakeGraphqlPort`, `RecordingGraphqlPort`
- **Scenario to Implement**: Wrap `FakeGraphqlPort` inside `RecordingGraphqlPort` for unary success, scripted `AppFailure`, delayed execution, and multi-event `streamResponses` subscriptions. Inspect captured `GraphqlCall` entries, `executedDocuments`, and `subscribedDocuments`.
- **Assertions Required**:
  - `FakeGraphqlPort` returns scripted envelope, scripted `AppFailure`, and ordered `streamResponses`.
  - `RecordingGraphqlPort` captures exact `GraphqlCall` fields (`document`, `operationName`, `kind`, `variables`, `subscribed`) in order.
  - Delay parameter measurably waits before yielding scripted output.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Confirm `RecordingGraphqlPort` encodes variables via `operation.encode(variables)` even when `variables` is null.

## 5. Public API Coverage Accounting

| Package | Barrel | Total Symbols | Primary Symbols | Zorphy Companions (Parents) | Covered by REQs | Unaccounted |
| ------- | ------ | ------------- | --------------- | --------------------------- | --------------- | ----------- |
| `zuraffa_graphql` | `zuraffa_graphql.dart` | `51` | `29` | `22 (5)` | `REQ-01..REQ-07` | `0` |
| `zuraffa_graphql` | `testing.dart` | `3` | `3` | `0 (0)` | `REQ-08` | `0` |

*Zorphy companion parents in `zuraffa_graphql.dart` (5 parents, 22 companion symbols): `GraphqlError`, `GraphqlRequest`, `GraphqlSourceLocation`, `GraphqlUpload`, `GraphqlWireResponse`.*

## 6. Gap & Workaround Log

Appended in real time by `package-example-build` whenever a real package or ecosystem misfire is discovered and filed via `/oracle-create-issue`.

| Req ID | Owning Repo | Misfire Summary | Issue (`/oracle-create-issue`) | Workaround / Status |
| ------ | ----------- | --------------- | ------------------------------ | ------------------- |
