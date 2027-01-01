import 'package:zuraffa_core/zuraffa_core.dart';

import '../cancellation.dart';
import '../wire/graphql_request.dart';
import '../wire/graphql_response.dart';

/// A GraphQL-aware layer of the interceptor chain.
///
/// It is a [ZfaMiddleware] over `GraphqlRequest -> GraphqlWireResponse`, so
/// the chain is the kernel's own onion: `RetryMiddleware`,
/// `TelemetryMiddleware`, `PolicyMiddleware` and - once published -
/// `CircuitBreakerMiddleware` from `zuraffa_core` compose with these layers
/// unchanged.
///
/// Unary calls run the whole onion. Subscriptions cannot (their result is a
/// stream, not a future), so they run only the request-shaping phase:
/// [interceptRequest] is applied in order before the subscription opens. That
/// is where auth headers and dynamic headers belong.
abstract class GraphqlInterceptor
    implements ZfaMiddleware<GraphqlRequest, GraphqlWireResponse> {
  const GraphqlInterceptor();

  /// Shapes [request] before it leaves the client.
  ///
  /// Called for every unary operation (through [intercept]) and every
  /// subscription. Returns the request unchanged by default.
  Future<GraphqlRequest> interceptRequest(
    GraphqlRequest request,
    ZfaContext context,
  ) async => request;

  @override
  Future<Result<GraphqlWireResponse, AppFailure>> intercept(
    GraphqlRequest input,
    ZfaContext context,
    ZfaNext<GraphqlRequest, GraphqlWireResponse> next,
  ) async {
    return next(await interceptRequest(input, context), context);
  }
}

/// Adds an `Authorization` header from an async, rotatable token source.
///
/// The token is read per request, so a rotation is picked up immediately. When
/// [onUnauthenticated] is supplied and the call answers an
/// [UnauthenticatedFailure], it is asked to renew the token; a `true` answer
/// retries the call once with the renewed credential.
///
/// `zuraffa_core`'s `SecureCredentialService` is the eventual provider of
/// [token]; until it is published the source is any async callback, which a
/// host can back with its own secure store.
final class AuthTokenInterceptor extends GraphqlInterceptor {
  const AuthTokenInterceptor({
    required this.token,
    this.header = 'authorization',
    this.scheme = 'Bearer',
    this.onUnauthenticated,
  });

  /// Reads the current access token, or `null` when there is none.
  final Future<String?> Function() token;

  /// The header the token is written to.
  final String header;

  /// The scheme prefixed to the token (`Bearer` by default).
  final String scheme;

  /// Renews the credential after an authentication failure.
  ///
  /// Returns `true` when a fresh token is available and the call may be
  /// retried.
  final Future<bool> Function()? onUnauthenticated;

  @override
  Future<GraphqlRequest> interceptRequest(
    GraphqlRequest request,
    ZfaContext context,
  ) async {
    final value = await token();
    if (value == null || value.isEmpty) return request;
    return request.copyWith(
      headers: <String, String>{...request.headers, header: '$scheme $value'},
    );
  }

  @override
  Future<Result<GraphqlWireResponse, AppFailure>> intercept(
    GraphqlRequest input,
    ZfaContext context,
    ZfaNext<GraphqlRequest, GraphqlWireResponse> next,
  ) async {
    var result = await next(await interceptRequest(input, context), context);
    final renew = onUnauthenticated;
    if (renew == null) return result;
    if (result case Err<GraphqlWireResponse, AppFailure>(:final failure)
        when failure is UnauthenticatedFailure) {
      if (await renew()) {
        result = await next(await interceptRequest(input, context), context);
      }
    }
    return result;
  }
}

/// Injects headers computed per request - the seam a market/locale context
/// (language, country, currency) plugs into.
///
/// `zuraffa_core`'s `ZfaMarketContext` is the eventual source of these
/// headers; until it is published any callback can supply them.
final class HeaderInterceptor extends GraphqlInterceptor {
  const HeaderInterceptor({required this.headers});

  /// Computes the headers for one request.
  final Map<String, String> Function(ZfaContext context) headers;

  @override
  Future<GraphqlRequest> interceptRequest(
    GraphqlRequest request,
    ZfaContext context,
  ) async {
    final injected = headers(context);
    if (injected.isEmpty) return request;
    return request.copyWith(
      headers: <String, String>{...request.headers, ...injected},
    );
  }
}

/// Retries a failed call only when replaying it is safe.
///
/// A request is replayed when [GraphqlRequest.idempotent] is true (queries by
/// default, mutations only when the operation opts in) and the [AppFailure]
/// is retryable - optionally narrowed by [retryOn]. Waits run on [clock] (or
/// the context clock), so a virtual clock makes backoff instant and exact.
final class IdempotentRetryInterceptor extends GraphqlInterceptor {
  IdempotentRetryInterceptor({
    this.maxAttempts = 3,
    this.backoff = const Duration(milliseconds: 200),
    this.clock,
    this.retryOn,
  }) {
    if (maxAttempts < 1) {
      throw ArgumentError.value(
        maxAttempts,
        'maxAttempts',
        'must allow at least one attempt',
      );
    }
    if (backoff.isNegative) {
      throw ArgumentError.value(backoff, 'backoff', 'must not be negative');
    }
  }

  /// Total number of attempts, the first included.
  final int maxAttempts;

  /// Base wait between attempts; attempt `n` waits `n * backoff`.
  final Duration backoff;

  /// The clock the wait runs on; [ZfaContext.clock] when `null`.
  final ZfaClock? clock;

  /// Narrows which retryable failures are retried.
  final bool Function(AppFailure failure)? retryOn;

  @override
  Future<Result<GraphqlWireResponse, AppFailure>> intercept(
    GraphqlRequest input,
    ZfaContext context,
    ZfaNext<GraphqlRequest, GraphqlWireResponse> next,
  ) async {
    if (maxAttempts == 1) return next(input, context);
    Result<GraphqlWireResponse, AppFailure>? last;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      if (attempt > 1) {
        if (!input.idempotent) return last!;
        context.throwIfCancelled();
        final wait = backoff * attempt;
        final deadline = context.deadline;
        final remaining = deadline == null
            ? wait
            : deadline.difference(context.clock.now);
        final effectiveWait = remaining.isNegative
            ? Duration.zero
            : (remaining < wait ? remaining : wait);
        final cancellation = CancellationScope(context);
        try {
          await Future.any<void>([
            (clock ?? context.clock).sleep(effectiveWait),
            cancellation.signal,
          ]);
        } finally {
          cancellation.dispose();
        }
        context.throwIfCancelled();
      }
      last = await next(input, context);
      if (last case Ok<GraphqlWireResponse, AppFailure>()) return last;
      final failure = last.errorOrNull!;
      if (!failure.isRetryable) return last;
      final narrowed = retryOn;
      if (narrowed != null && !narrowed(failure)) return last;
    }
    return last!;
  }
}

/// The events a [TelemetryInterceptor] reports.
enum GraphqlTelemetryEvent {
  /// The request is about to run.
  start,

  /// The request answered a wire response.
  success,

  /// The request answered a failure.
  failure,
}

/// The sink a [TelemetryInterceptor] reports to - the seam an OpenTelemetry
/// span exporter plugs into.
///
/// The driver stays telemetry-library-free; a host adapter turns these events
/// into spans, metrics or logs.
abstract interface class GraphqlTelemetrySink {
  /// Reports [event] for [request]; [failure] is set on
  /// [GraphqlTelemetryEvent.failure].
  void onEvent(
    GraphqlTelemetryEvent event,
    GraphqlRequest request,
    ZfaContext context, {
    AppFailure? failure,
  });
}

/// Taps every pass of the chain and reports it to a [GraphqlTelemetrySink].
///
/// The layer is a pure observer: it never rewrites the request or the result.
final class TelemetryInterceptor extends GraphqlInterceptor {
  const TelemetryInterceptor({this.sink});

  /// Receives the events; a `null` sink makes the layer a no-op.
  final GraphqlTelemetrySink? sink;

  @override
  Future<Result<GraphqlWireResponse, AppFailure>> intercept(
    GraphqlRequest input,
    ZfaContext context,
    ZfaNext<GraphqlRequest, GraphqlWireResponse> next,
  ) async {
    final tap = sink;
    if (tap == null) return next(input, context);
    tap.onEvent(GraphqlTelemetryEvent.start, input, context);
    final result = await next(input, context);
    switch (result) {
      case Ok<GraphqlWireResponse, AppFailure>():
        tap.onEvent(GraphqlTelemetryEvent.success, input, context);
      case Err<GraphqlWireResponse, AppFailure>(:final failure):
        tap.onEvent(
          GraphqlTelemetryEvent.failure,
          input,
          context,
          failure: failure,
        );
    }
    return result;
  }
}

/// Composes [interceptors] into an onion around [handler].
///
/// Thin sugar over the kernel's [ZfaPipeline] so callers do not spell the
/// generic types; the semantics (outermost first, typed failures caught at the
/// boundary) are the kernel's.
final class GraphqlInterceptorChain {
  GraphqlInterceptorChain({
    required List<ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>
    interceptors,
  }) : interceptors =
           List<
             ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>
           >.unmodifiable(
             List<ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>.of(
               interceptors,
             ),
           ),
       _pipeline = ZfaPipeline<GraphqlRequest, GraphqlWireResponse>(
         middlewares: interceptors,
       );

  /// The layers, outermost first.
  final List<ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>> interceptors;

  final ZfaPipeline<GraphqlRequest, GraphqlWireResponse> _pipeline;

  /// Runs [request] through every layer into [handler].
  Future<Result<GraphqlWireResponse, AppFailure>> run(
    GraphqlRequest request,
    ZfaContext context, {
    required ZfaHandler<GraphqlRequest, GraphqlWireResponse> handler,
  }) => _pipeline.run(request, context, handler: handler);

  /// Applies only the request-shaping phase of the [GraphqlInterceptor]
  /// layers, in order - what a subscription does before it opens.
  Future<GraphqlRequest> shape(
    GraphqlRequest request,
    ZfaContext context,
  ) async {
    var shaped = request;
    for (final interceptor in interceptors) {
      if (interceptor is GraphqlInterceptor) {
        shaped = await interceptor.interceptRequest(shaped, context);
      }
    }
    return shaped;
  }
}
