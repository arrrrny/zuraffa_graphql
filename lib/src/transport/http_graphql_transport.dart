import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:zuraffa_core/zuraffa_core.dart';

import '../failure/graphql_failure_mapper.dart';
import '../wire/graphql_error.dart';
import '../wire/graphql_request.dart';
import '../wire/graphql_response.dart';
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
    // The kernel exposes cancellation as the public `onCancel` future; there
    // is no public detachable registration (`addCancelListener` is
    // `@internal`), so the listener stays on the token. A request-scoped child
    // token releases it with the request.
    unawaited(
      context.cancellation.onCancel.then((_) {
        if (!abortTrigger.isCompleted) abortTrigger.complete();
      }),
    );
    Timer? deadlineTimer;
    final deadline = context.deadline;
    if (deadline != null) {
      final remaining = deadline.difference(context.clock.now);
      deadlineTimer = Timer(
        remaining.isNegative ? Duration.zero : remaining,
        () {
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
      final body = await streamed.stream.bytesToString();
      final headers = streamed.headers;
      final status = streamed.statusCode;

      final aborted = context.abortFailure;
      if (aborted != null) return Err(aborted);

      final errors = _tryParseErrors(body);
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
            message: body,
            requestUri: endpoint,
            errors: errors,
          ),
        );
      }

      final Object? decoded;
      try {
        decoded = jsonDecode(body);
      } on FormatException catch (error) {
        return Err(
          AppFailure.network(
            message: 'Malformed GraphQL response: $error',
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
        final response = GraphqlWireResponse.fromWire(
          wire,
          mode: ZorphyWireMode.strict,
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
      return Err(
        context.abortFailure ??
            AppFailure.cancelled(message: 'GraphQL request aborted'),
      );
    } catch (error, stackTrace) {
      final aborted = context.abortFailure;
      if (aborted != null) return Err(aborted);
      return Err(GraphqlFailureMapper.fromException(error, stackTrace));
    } finally {
      deadlineTimer?.cancel();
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

  static List<GraphqlError> _tryParseErrors(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return const <GraphqlError>[];
      final errors = decoded['errors'];
      if (errors is! List) return const <GraphqlError>[];
      final parsed = <GraphqlError>[];
      for (final entry in errors) {
        if (entry is! Map) continue;
        final wire = <String, Object?>{
          for (final field in entry.entries) field.key.toString(): field.value,
        };
        final result = GraphqlError.fromWire(wire);
        if (result case BoundaryOk<GraphqlError>(:final value)) {
          parsed.add(value);
        }
      }
      return parsed;
    } on FormatException {
      return const <GraphqlError>[];
    }
  }
}
