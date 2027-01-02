import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:zuraffa_core/zuraffa_core.dart';

import '../cancellation.dart';
import '../failure/graphql_failure_mapper.dart';
import '../wire/graphql_error.dart';
import '../wire/graphql_request.dart';
import '../wire/graphql_response.dart';
import '../wire/graphql_wire_decoding.dart';
import 'graphql_transport.dart';
import 'persisted_query.dart';

/// GraphQL over HTTP (the GraphQL-over-HTTP convention).
///
/// Every call is cancellable in flight: the request is an `AbortableRequest`
/// whose abort trigger fires on `context.cancellation` or `context.deadline`,
/// so a cancelled request closes its socket instead of running to completion
/// in the background. The response envelope keeps the HTTP headers and status.
///
/// Client ownership: a client passed to the constructor belongs to the caller
/// and is never closed here; the transport closes only the client it created
/// itself.
final class HttpGraphqlTransport implements GraphqlTransport {
  HttpGraphqlTransport({
    required this.endpoint,
    http.Client? client,
    this.defaultHeaders = const <String, String>{},
    this.persistedQueries = false,
    String Function(String document)? hashDocument,
    this.maxResponseBytes = 16777216,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _hashDocument = hashDocument ?? GraphqlPersistedQuery.sha256Hex;

  /// The GraphQL endpoint.
  final Uri endpoint;

  /// Headers merged under every request's own headers.
  final Map<String, String> defaultHeaders;

  /// Whether Automatic Persisted Queries are attempted.
  ///
  /// When on, the first attempt sends only the SHA-256 hash; a server that
  /// answers `PersistedQueryNotFound` makes the transport retry once with the
  /// full document (the APQ handshake).
  final bool persistedQueries;

  /// The largest response body the transport reads, in bytes.
  ///
  /// A body that crosses the limit aborts the request and answers a protocol
  /// [NetworkFailure]; the default is 16 MiB, far above any GraphQL answer.
  final int maxResponseBytes;

  final http.Client _client;
  final bool _ownsClient;
  final String Function(String document) _hashDocument;
  bool _closed = false;

  /// Whether [close] has already run.
  bool get isClosed => _closed;

  @override
  Future<Result<GraphqlWireResponse, AppFailure>> send(
    GraphqlRequest request, {
    required ZfaContext context,
  }) async {
    if (_closed) {
      return Err(
        AppFailure.unexpected(message: 'HttpGraphqlTransport is closed'),
      );
    }
    final first = await _dispatch(request, context, hashOnly: persistedQueries);
    if (!persistedQueries) return first;
    final wire = first.valueOrNull;
    if (wire == null || !_isPersistedQueryNotFound(wire.errors)) return first;
    return _dispatch(request, context, hashOnly: false);
  }

  @override
  Stream<Result<GraphqlWireResponse, AppFailure>> subscribe(
    GraphqlRequest request, {
    required ZfaContext context,
  }) {
    return Stream<Result<GraphqlWireResponse, AppFailure>>.value(
      Err(
        AppFailure.unexpected(
          message:
              'HttpGraphqlTransport cannot carry subscriptions; '
              'use WsGraphqlTransport',
        ),
      ),
    );
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (_ownsClient) _client.close();
  }

  Future<Result<GraphqlWireResponse, AppFailure>> _dispatch(
    GraphqlRequest request,
    ZfaContext context, {
    required bool hashOnly,
  }) async {
    final abort = context.abortFailure;
    if (abort != null) return Err(abort);

    final abortTrigger = Completer<void>();
    // The request-scoped child token releases this callback from the parent
    // token when the request ends (see CancellationScope).
    final cancellation = CancellationScope(context);
    unawaited(
      cancellation.signal.then((_) {
        if (!abortTrigger.isCompleted) abortTrigger.complete();
      }),
    );
    Timer? deadlineTimer;
    // The timer runs on the context clock, so it fires exactly when the clock
    // crosses the deadline and completes the abort trigger; the catch below
    // reads the same clock's abort failure, so the verdict is consistent. The
    // deadlineElapsed flag records that the timer fired even when the catch
    // observes the clock not yet past the deadline, so an in-flight deadline
    // elapse is reported as a timeout rather than a cancellation.
    var deadlineElapsed = false;
    final deadline = context.deadline;
    if (deadline != null) {
      final remaining = deadline.difference(context.clock.now);
      deadlineTimer = context.clock.createTimer(
        remaining.isNegative ? Duration.zero : remaining,
        () {
          deadlineElapsed = true;
          if (!abortTrigger.isCompleted) abortTrigger.complete();
        },
      );
    }

    try {
      final request_ = _buildRequest(
        request,
        abortTrigger.future,
        hashOnly: hashOnly,
      );
      final streamed = await _client.send(request_);
      final buffer = BytesBuilder(copy: false);
      var received = 0;
      await for (final chunk in streamed.stream) {
        received += chunk.length;
        if (received > maxResponseBytes) {
          if (!abortTrigger.isCompleted) abortTrigger.complete();
          return Err(
            AppFailure.network(
              message: 'GraphQL response exceeded $maxResponseBytes bytes',
              requestUri: endpoint,
              reason: NetworkFailureReason.protocol,
            ),
          );
        }
        buffer.add(chunk);
      }
      final body = utf8.decode(buffer.takeBytes());
      final headers = streamed.headers;
      final status = streamed.statusCode;

      final aborted = context.abortFailure;
      if (aborted != null) return Err(aborted);

      final decoded = _tryDecode(body);
      final errors = _errorsOfDecoded(decoded);
      if (status < 200 || status >= 300) {
        // Apollo/Yoga answer a hash miss with HTTP 400; the APQ handshake
        // still owns that answer, so retry with the document before mapping
        // the status into a failure.
        if (hashOnly && _isPersistedQueryNotFound(errors)) {
          return await _dispatch(request, context, hashOnly: false);
        }
        return Err(
          GraphqlFailureMapper.fromHttpStatus(
            status,
            headers: headers,
            message: _summary(body),
            requestUri: endpoint,
            errors: errors,
          ),
        );
      }

      if (decoded is _MalformedJson) {
        return Err(
          AppFailure.network(
            message: 'Malformed GraphQL response',
            statusCode: status,
            requestUri: endpoint,
            reason: NetworkFailureReason.protocol,
          ),
        );
      }
      if (decoded is! Map) {
        return Err(
          AppFailure.network(
            message:
                'A GraphQL response must be a JSON object, '
                'got ${decoded.runtimeType}',
            statusCode: status,
            requestUri: endpoint,
            reason: NetworkFailureReason.protocol,
          ),
        );
      }
      final wire = <String, Object?>{
        for (final entry in decoded.entries) entry.key.toString(): entry.value,
      };
      try {
        // Inbound payloads are decoded tolerantly: a server may add keys this
        // driver does not model (incremental-delivery fields, vendor error
        // keys), and an unknown key must not fail an otherwise valid
        // response. Strict mode is for data this package produces.
        final response = GraphqlWireResponse.fromWire(
          normalizeInboundResponse(wire),
          mode: ZorphyWireMode.tolerant,
        ).getOrThrow();
        return Ok(response.copyWith(headers: headers, statusCode: status));
      } on StateError catch (error) {
        return Err(
          AppFailure.network(
            message: error.message,
            statusCode: status,
            requestUri: endpoint,
            reason: NetworkFailureReason.protocol,
          ),
        );
      }
    } on http.RequestAbortedException {
      final deadline = context.deadline;
      // A deadline that elapsed is a timeout even when abortFailure lags (CI
      // flake: an expired real-clock deadline returned null here and fell
      // through to CancelledFailure).
      if (deadline != null && !context.clock.now.isBefore(deadline)) {
        return Err(AppFailure.timeout(message: 'Deadline exceeded'));
      }
      return Err(
        context.abortFailure ??
            (deadlineElapsed
                ? AppFailure.timeout(message: 'Deadline exceeded')
                : AppFailure.cancelled(message: 'GraphQL request aborted')),
      );
    } on Exception catch (error, stackTrace) {
      final aborted = context.abortFailure;
      if (aborted != null) return Err(aborted);
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
    } on Error catch (error, stackTrace) {
      final aborted = context.abortFailure;
      if (aborted != null) return Err(aborted);
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
    } on AppFailure catch (error, stackTrace) {
      final aborted = context.abortFailure;
      if (aborted != null) return Err(aborted);
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
    } finally {
      deadlineTimer?.cancel();
      cancellation.dispose();
    }
  }

  http.BaseRequest _buildRequest(
    GraphqlRequest request,
    Future<void> abortTrigger, {
    required bool hashOnly,
  }) {
    // Normalize the header names: a caller-supplied `Content-Type` or
    // `Authorization` must not survive beside the transport's own lowercase
    // one as a second, conflicting entry. Request headers win over defaults.
    final headers = <String, String>{};
    for (final entry in defaultHeaders.entries) {
      headers[entry.key.toLowerCase()] = entry.value;
    }
    for (final entry in request.headers.entries) {
      headers[entry.key.toLowerCase()] = entry.value;
    }
    final payload = request.toWire();
    if (persistedQueries) {
      payload['extensions'] = <String, Object?>{
        ...request.extensions,
        'persistedQuery': <String, Object?>{
          'version': 1,
          'sha256Hash': _hashDocument(request.document),
        },
      };
      // The APQ first attempt is hash-only; the retry carries the document so
      // the server can register the hash.
      if (hashOnly) payload.remove('query');
    }

    if (request.uploads.isEmpty) {
      headers['content-type'] = 'application/json';
      return http.AbortableRequest('POST', endpoint, abortTrigger: abortTrigger)
        ..headers.addAll(headers)
        ..body = jsonEncode(payload);
    }

    final operations = <String, Object?>{...payload};
    final variables = operations['variables'];
    if (variables is Map<String, Object?>) {
      operations['variables'] = Map<String, Object?>.of(variables);
    }
    final map = <String, List<String>>{};
    final files = <http.MultipartFile>[];
    for (var index = 0; index < request.uploads.length; index++) {
      final upload = request.uploads[index];
      map['$index'] = <String>[upload.path];
      files.add(
        http.MultipartFile.fromBytes(
          '$index',
          upload.bytes,
          filename: upload.filename,
        ),
      );
    }
    final multipart = http.AbortableMultipartRequest(
      'POST',
      endpoint,
      abortTrigger: abortTrigger,
    )..headers.addAll(headers);
    multipart.fields['operations'] = jsonEncode(operations);
    multipart.fields['map'] = jsonEncode(map);
    multipart.files.addAll(files);
    return multipart;
  }

  static bool _isPersistedQueryNotFound(Iterable<GraphqlError> errors) {
    for (final error in errors) {
      final code = error.code;
      if (code == 'PERSISTED_QUERY_NOT_FOUND' ||
          code == 'PERSISTED_QUERY_NOT_SUPPORTED' ||
          error.message.contains('PersistedQueryNotFound')) {
        return true;
      }
    }
    return false;
  }

  static Object? _tryDecode(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      return const _MalformedJson();
    }
  }

  static List<GraphqlError> _errorsOfDecoded(Object? decoded) {
    if (decoded is! Map) return const <GraphqlError>[];
    final errors = decoded['errors'];
    if (errors is! List) return const <GraphqlError>[];
    return <GraphqlError>[for (final entry in errors) decodeErrorEntry(entry)];
  }

  static String _summary(String body) => body.length <= 512
      ? body
      : '${body.substring(0, 512)}… (${body.length} bytes)';
}

/// A marker for a body that is not JSON: it decoded to nothing usable, so the
/// transport answers a protocol failure without carrying the raw text.
final class _MalformedJson {
  const _MalformedJson();
}
