## 8.0.0-dev.76 - 2027-01-02

Release 8.0.0-dev.76 on the zorphy 5.0.0 line (zorphy/zorphy_annotation ^5.0.0, zuraffa_core ^8.0.0-dev.76, zuraffa_ci 1.5.15, mutation_test 2.0.13, mutation_gate 0.20.6); regenerated the wire and example Zorphy parts for zorphy 5.0.0 and refreshed the api.txt golden.

## 8.0.0-dev.72 - 2026-12-30

Release 8.0.0-dev.72: core/codegen 8.0.0-dev.72, zorphy 3.11.8, zuraffa_ci 1.5.13, mutation_test 2.0.11, mutation_gate 0.20.2

## 8.0.0-dev.70 - 2026-12-28

Mono-version alignment to 8.0.0-dev.70 (zuraffa_core ^8.0.0-dev.70, zorphy 3.11.7, zuraffa_ci 1.5.12, mutation_gate 0.20.1, mutation_test 2.0.9).

## 8.0.0-dev.66 - 2026-12-25

8.0.0-dev.66 train line (core/codegen/zuraffa/flutter dev.66), zorphy 3.11.4, mutation_gate 0.19.0, mutation_test 2.0.7, zuraffa_ci 1.5.8.

## 8.0.0-dev.63 - 2026-12-23

dev.63 release: zorphy 3.11.2, zuraffa_ci 1.5.7, mutation_test 2.0.5, mutation_gate 0.18.7

## 8.0.0-dev.61 - 2026-12-23

dev.61 release: zorphy 3.11.1, zuraffa_ci 1.5.5, mutation_test 2.0.4, mutation_gate 0.18.6

## 8.0.0-dev.60 - 2026-12-22

dev.60 release: zorphy 3.11.0, zuraffa_ci 1.5.4, mutation_test 2.0.3, mutation_gate 0.18.5

## 8.0.0-dev.59 - 2026-12-22

dev.59 release: zorphy 3.11.0, zuraffa_ci 1.5.4, mutation_test 2.0.3, mutation_gate 0.18.5

## 8.0.0-dev.58 - 2026-12-21

- Mono-version fleet alignment to 8.0.0-dev.58; internal dependencies refreshed; xml override 7.1.0.

## 8.0.0-dev.47 - 2026-12-17

8.0.0-dev.47: zorphy 3.9.6 line alignment

## 8.0.0-dev.46 - 2026-12-17

8.0.0-dev.46: carry the closed-upstream fix #2156 so locked consumers can proceed

## 8.0.0-dev.45 - 2026-12-17

Zuraffa 8.0.0-dev.45: zorphy ^3.9.5, zuraffa_core ^8.0.0-dev.45

## Unreleased - Zuraffa v8 protocol driver rewrite

`zuraffa_graphql` is now a hand-written Layer 1.5 GraphQL **protocol driver** over `zuraffa_core`, replacing the v7 codegen surface (issue #11).

- **Runtime dependency floor** -- `graphql_plus`, `gql`, `code_builder`, `dart_style`, `args` and `path` are gone, along with the duplicated `zuraffa_codegen` GraphQL generators. Runtime deps: `zuraffa_core`, `zorphy_annotation`, `http`, `web_socket_channel`, `meta`.
- **Typed operations** -- `GraphqlOperation<TVariables, TData>` carries a pre-printed document (no runtime `gql()` parsing), an optional variable encoder and a `ZorphyBoundaryResult` data decoder.
- **Transports** -- `HttpGraphqlTransport` (in-flight abort from `ZfaContext` cancellation/deadline, response headers/status/extensions kept, APQ, multipart uploads) and `WsGraphqlTransport` (`graphql-transport-ws`: init/ack, ping/pong, subscriptions, reconnect with `ZfaClock` backoff and re-subscribe, clean `complete` on cancel).
- **Interceptor chain** -- `GraphqlInterceptor` layers over the kernel's `ZfaMiddleware`, with auth-token rotation, dynamic headers, idempotent-only retry and telemetry. Kernel layers such as `RetryMiddleware` and `TelemetryMiddleware` compose in the same chain; `CircuitBreakerMiddleware`, `ZfaMarketContext`, `SecureCredentialService` and `ZfaFlightRecorder` plug in the same way as `zuraffa_core` publishes them.
- **Typed failures** -- HTTP 401/403/404/408/409/429/5xx and GraphQL `extensions.code` map onto the kernel `AppFailure` union.
- **Sync** -- `GraphqlSyncTransport` implements the kernel `ZfaSyncTransport` over a typed pull/push operation pair.
- **Testing** -- `package:zuraffa_graphql/testing.dart` ships `FakeGraphqlPort` and `RecordingGraphqlPort`.
- **Gates** -- strict `analysis_options.yaml`, an `api.txt` snapshot, and CI jobs for security, 100% line coverage and a sharded 100% mutation gate.
- **`copyWith` sentinel semantics** -- the generated `copyWith` on the wire archetypes treats an explicitly passed `null` as a clear, unlike the hand-written one that kept the old value: `GraphqlRequest.copyWith(operationName: null)` now drops the operation name, with no compile error at the call site. Omit the argument to keep a field (`clearOperationName()` is not needed; `copyWith(operationName: null)` is the clear).

## 8.0.0-dev.33 - 2026-12-12

Zuraffa v8 migration (issue #7): the package now builds on the `zuraffa_core: ^8.0.0-dev.34` kernel with zero `package:zuraffa` and zero `get_it`/`provider`.

- **Kernel dependency** -- `zuraffa: ^7.6.1` replaced by `zuraffa_core: ^8.0.0-dev.34`; the local `dependency_overrides` block is gone.
- **GraphQL surface ownership** -- the schema model, SDL/introspection readers and code generators that used to be reached through `package:zuraffa` are now owned here under `lib/src/graphql/` and exported from the package barrel.
- **`GraphqlModule`** -- the v8 capability module with the three-phase lifecycle (`registerDescriptors`, `configure`, `start`/`stop`), constructor-injected collaborators and an idempotent `stop`. The dependency floor is `^8.0.0-dev.34`: the issue names dev.33, but `ZfaModule` and `NetworkFailure(reason:, vendorCode:)` first shipped in dev.34 (published 2026-12-12).
- **Capability port** -- `GraphqlPort` / `GraphqlClientAdapter`: every method takes a trailing `ZfaContext` and answers `Future<Result<T, AppFailure>>` (streams emit the unwrapped failure on `onError`), mapping transport errors to `NetworkFailure`/`TimeoutFailure` and never to v7 vocabulary.
- **Generated code** -- datasources emit `Future<Result<T, AppFailure>>` / `Stream<Result<T, AppFailure>>` with `Ok`/`Err` and v8 failures; `configureGraphqlDi` wires every datasource and repository by constructor injection into `GraphqlModule` instead of registering them in `ZuraffaContainer`.
- **Signals removed** -- `SignalResult`/`StreamToSignalResultAdapter` replaced by the kernel `Result`; `SubscriptionStream.toResilientResultStream()` keeps the reconnect behavior.

## 7.6.1 - 2026-11-20

7.6.1: pub.dev score improvements across the fleet — added a pana-recognized example/README.md to 12 packages (zuraffa_observability, session, storage, graphql, minio, tui, ffi, vendure, flutter, inappwebview, ocr, purchase); cleared all analyzer infos in zuraffa and zuraffa_flutter (deprecated flutter/material.dart -> material_ui, withOpacity -> withValues) for 50/50 static analysis.

## 7.6.0 - 2026-11-19

Fleet release 7.6.0: zuraffa_observability moves its OTel base to dartastic_opentelemetry with a sealed test-capture seam + facade re-exports (issue #4); zuraffa_vendure + zuraffa_graphql adopt graphql_plus ^5.3.0; fleet-wide zorphy/zorphy_annotation raised to ^2.5.1 with all entities regenerated from scratch.

## 7.5.0 - 2026-11-15

Release 7.5.0: Signal-backed view-state migration template with SignalScope ownership (#2076); signal listener/subscription cleanup on eager-delivery throw (#2081, #2083); UseCase/StreamUseCase catch-all SEVERE logs now carry the cause (#2077, #2079); dependencies upgraded and pinned to latest resolvable.

## 7.4.2 - 2026-11-12

Adopt `graphql_plus` ^5.2.6 (pub.dev, arrrrny fork) in place of stock `graphql` `^5.2.4` -- ships the QueryManager double-completion hardening (guarded settle, subscription cancellation, `No element` on empty streams) that is the root cause behind the vendure #4/#8 timeout-storm family. Import surface and generated-code semantics unchanged: `package:graphql/client.dart` becomes `package:graphql_plus/graphql_plus.dart` (the fork keeps the identical export barrel and lib/src layout). Closes #1.

Maintenance note: `graphql_plus` is a temporary fork published by an unverified uploader, and this package takes its whole network stack from it. The exit plan is to move back to upstream `graphql` as soon as it ships the QueryManager fix; prefer a verified publisher for the fork in the meantime. Track this in #1.

## 7.4.1 - 2026-11-11

Fleet release 7.4.1: core adds zfa tunnel (Cloudflare-hosted MCP servers), MCP streamable-HTTP transport with usecase tools, blocking lifecycle hooks (#2032), typed tool param coercion (#2061); whole fleet mono-aligned to 7.4.1.

## 7.3.6 - 2026-11-02

- Mono-version fleet alignment to 7.3.6; internal dependencies refreshed; xml override 7.1.0.

## 7.3.2 - 2026-10-31

Mono-version fleet alignment to 7.3.2: outbound send port lands in zuraffa_intents (shareText/shareFiles behind ShareIntentService); the whole family ships at one version.

## 7.3.0 - 2026-10-28

- Mono-version fleet alignment: the whole zuraffa family ships at 7.3.0 together with the core.
- `zuraffa` dependency constraints unified to ^7.3.0; cross-family constraints move with the release.
- Fleet-wide `dependency_overrides: xml: 7.1.0`; README install guides refreshed to 7.3.0.

## 7.2.0 - 2026-10-28

- Mono-version fleet alignment: the whole zuraffa family now ships at the same version as the core.
- `zuraffa` dependency constraint unified to ^7.2.0 across the fleet.
- zuraffa_storage now wraps the maintained `zuraffa_minio` fork instead of the abandoned `minio` package (xml 7 compatible).
- Fleet-wide `dependency_overrides: xml: 7.1.0` policy; README install guides refreshed to the release version.

# Changelog

## 0.1.1

- Drop the local-sibling `dependency_overrides` entry: the hosted
  `zuraffa: ^7.0.0` constraint resolves on its own now that zuraffa 7.x is
  published, so development no longer needs the path pin.
- `test` bumped to `^1.33.0`.

## 0.1.0

- Initial standalone release: split from the zuraffa monorepo
  (`packages/zuraffa_graphql`) into its own repository with full
  git history preserved (issue #1690 §4).
- Publish shape for independent releases: hosted `zuraffa: ^7.0.0`
  constraint with a local-sibling `dependency_overrides` entry for
  development.
