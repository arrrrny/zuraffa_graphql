import 'package:zuraffa_core/zuraffa_core.dart';

import '../port/graphql_client.dart';
import '../port/graphql_port.dart';
import '../transport/graphql_transport.dart';
import '../wire/graphql_request.dart';
import '../wire/graphql_response.dart';

/// The GraphQL capability module for Zuraffa v8.
///
/// A module is a composition unit with an ordered lifecycle, never a service
/// locator: every collaborator is constructor-injected and the lifecycle is
/// the three-phase [ZfaModule] contract. This module registers no Zorphy
/// entities and contributes nothing to the bootstrap builder - it owns one
/// resource, the transport, and releases it exactly once in [stop].
///
/// Leak-freedom is the contract: [stop] closes the transport (and through it,
/// any `http.Client` the transport created), is idempotent, never throws, and
/// tolerates a partial [start]. A transport the caller shares with other
/// consumers is left open by passing `closeTransportOnStop: false`.
final class GraphqlModule extends ZfaModule {
  GraphqlModule({
    required GraphqlTransport transport,
    List<ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>> interceptors =
        const <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[],
    this.closeTransportOnStop = true,
  }) : _transport = transport,
       _interceptors = interceptors;

  /// Whether [stop] closes the injected transport.
  final bool closeTransportOnStop;

  final List<ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>> _interceptors;
  GraphqlTransport? _transport;
  GraphqlPort? _port;
  bool _stopped = false;

  @override
  String get id => 'zuraffa_graphql';

  @override
  Set<String> get dependsOn => const <String>{};

  /// The port this module owns, built lazily from the transport.
  ///
  /// Throws a [StateError] after [stop] - a stopped module hands out nothing.
  GraphqlPort get port {
    final existing = _port;
    if (existing != null) return existing;
    final transport = _transport;
    if (transport == null) {
      throw StateError('GraphqlModule is stopped: no transport available');
    }
    final built = GraphqlClient(
      transport: transport,
      interceptors: _interceptors,
    );
    _port = built;
    return built;
  }

  /// Phase 3: builds the port eagerly so a wiring mistake surfaces as a typed
  /// [Err] at startup instead of a raw throw on the first request.
  @override
  Future<Result<void, AppFailure>> start(ZfaContext context) async {
    final abort = context.abortFailure;
    if (abort != null) return Err(abort);
    try {
      port;
      return const Ok<void, AppFailure>(null);
    } on Exception catch (error, stackTrace) {
      return Err(AppFailure.from(error, stackTrace));
    } on Error catch (error, stackTrace) {
      return Err(AppFailure.from(error, stackTrace));
    } on AppFailure catch (error, stackTrace) {
      return Err(AppFailure.from(error, stackTrace));
    }
  }

  /// Reverse-order, idempotent shutdown.
  ///
  /// Releases the port and, when this module owns it, closes the transport
  /// exactly once. A close failure is swallowed: teardown has no caller to
  /// report to, and the resource is released either way.
  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _port = null;
    final transport = _transport;
    _transport = null;
    if (closeTransportOnStop && transport != null) {
      try {
        await transport.close();
      } on Exception {
        // Teardown is not a decision; the handle is dropped regardless.
      } on Error {
        // Teardown is not a decision; the handle is dropped regardless.
      } on AppFailure {
        // Teardown is not a decision; the handle is dropped regardless.
      }
    }
  }
}
