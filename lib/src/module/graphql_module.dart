import 'package:graphql_plus/graphql_plus.dart';
import 'package:zuraffa_core/zuraffa_core.dart';

import '../client/graphql_client_factory.dart';

/// The GraphQL capability module for Zuraffa v8.
///
/// A module is a composition unit with an ordered lifecycle, never a service
/// locator: it exposes no `get<T>()` / `register<T>(Object)`, keys nothing by
/// [Type], and every collaborator is constructor-injected. The lifecycle is
/// the three-phase [ZfaModule] contract (zuraffa_core#291):
///
/// 1. [registerDescriptors] — synchronous, before store construction.
/// 2. [configure] — synchronous, still pre-storage.
/// 3. [start] / [stop] — async, around the runtime's own recovery.
class GraphqlModule implements ZfaModule {
  GraphqlModule({
    this.config,
    this.services = const <Object>[],
    GraphQLClient? client,
  }) : _client = client;

  /// The endpoint, headers and subscription settings the client is built from.
  ///
  /// Optional when a ready-made client is injected.
  final GraphQLClientConfig? config;

  /// Explicitly wired services (datasources, repositories) built by
  /// `configureGraphqlDi` and owned by this module's lifecycle.
  final List<Object> services;

  GraphQLClient? _client;
  WebSocketLink? _wsLink;
  bool _stopped = false;

  @override
  String get id => 'zuraffa_graphql';

  @override
  Set<String> get dependsOn => const <String>{};

  /// Phase 1: registers entity descriptors.
  ///
  /// This capability ships no Zorphy entities, so it registers none.
  @override
  void registerDescriptors(ZfaTypeRegistry registry) {}

  /// Phase 2: contributes store adapters, failure classifiers and reactions.
  ///
  /// This module contributes nothing to the bootstrap builder today.
  @override
  void configure(ZfaBootstrapBuilder builder) {}

  /// The configured [GraphQLClient], built lazily on first access.
  GraphQLClient get client {
    if (_client == null) {
      final config = this.config;
      if (config == null) {
        throw StateError(
          'GraphqlModule has no client and no GraphQLClientConfig to build one.',
        );
      }
      final built = const GraphQLClientFactory().build(config);
      _client = built.client;
      _wsLink = built.wsLink;
      // A rebuild after `stop()` revives the module: the next `stop()` must
      // dispose the new link instead of returning early on a stale flag.
      _stopped = false;
    }
    return _client!;
  }

  /// Phase 3: async startup after store hydration.
  ///
  /// Builds the client eagerly so a bad endpoint/transport surfaces as a typed
  /// [Err] at startup instead of a raw throw on the first request.
  @override
  Future<Result<void, AppFailure>> start(ZfaContext context) async {
    final abort = context.abortFailure;
    if (abort != null) return Err<void, AppFailure>(abort);
    try {
      client;
      _stopped = false;
      return const Ok<void, AppFailure>(null);
    } catch (error, stackTrace) {
      return Err<void, AppFailure>(AppFailure.from(error, stackTrace));
    }
  }

  /// Reverse-order, idempotent shutdown.
  ///
  /// Releases the WebSocket link and the client exactly once; a second call (or
  /// a call after a partial [start]) is a no-op and never throws.
  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    final wsLink = _wsLink;
    _wsLink = null;
    _client = null;
    await wsLink?.dispose();
  }
}
