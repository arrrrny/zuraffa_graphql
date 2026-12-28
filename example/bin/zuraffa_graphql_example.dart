import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/testing.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';
import 'package:zuraffa_graphql_example/models.dart';

void _check(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}

void _checkEquals<T>(T actual, T expected, String message) {
  if (!ZorphyCollections.equals(actual, expected)) {
    throw StateError(
      'Assertion failed: $message (expected: $expected, actual: $actual)',
    );
  }
}

void _pass(String id, String title) {
  stdout.writeln('[PASS] $id: $title');
}

Future<void> main() async {
  try {
    await _runReq01();
    await _runReq02();
    await _runReq03();
    await _runReq04();
    await _runReq05();
    await _runReq06();
    await _runReq07();
    await _runReq08();
    stdout.writeln('ALL CHECKS PASSED');
  } catch (error, stackTrace) {
    stderr.writeln('EXAMPLE FAILED: $error');
    stderr.writeln(stackTrace);
    exitCode = 1;
  }
}

// ---------------------------------------------------------------------------
// REQ-01: Typed Operations & Wire Models with Zorphy Companion Round-Trips
// ---------------------------------------------------------------------------
Future<void> _runReq01() async {
  // GraphqlOperationKind + GraphqlOperation encode & idempotency semantics.
  _checkEquals(GraphqlOperationKind.values.length, 3, 'three operation kinds');

  final queryOp = GraphqlOperation<Map<String, Object?>, CatalogItem>(
    document: r'query Item($id: ID!) { item(id: $id) { id name priceCents } }',
    operationName: 'Item',
    kind: GraphqlOperationKind.query,
    decodeData: (data) =>
        CatalogItem.fromWire(data['item']! as Map<String, Object?>),
  );
  _check(queryOp.isIdempotent, 'query is idempotent by default');
  _check(queryOp.encode(null).isEmpty, 'null variables encode to empty map');
  _checkEquals(
    queryOp.encode(const <String, Object?>{'id': 'p1'})['id'],
    'p1',
    'map variables pass through',
  );

  final mutationOp = GraphqlOperation<String, CatalogItem>(
    document: r'mutation Rename($name: String!) { rename(name: $name) }',
    operationName: 'Rename',
    kind: GraphqlOperationKind.mutation,
    encodeVariables: (name) => <String, Object?>{'name': name},
    decodeData: CatalogItem.fromWire,
  );
  _check(!mutationOp.isIdempotent, 'mutation is non-idempotent by default');
  _checkEquals(
    mutationOp.encode('Widget')['name'],
    'Widget',
    'custom encodeVariables invoked',
  );

  final retryableMutationOp = GraphqlOperation<String, CatalogItem>(
    document: r'mutation Upsert($id: ID!) { upsert(id: $id) { id } }',
    kind: GraphqlOperationKind.mutation,
    retryable: true,
    encodeVariables: (id) => <String, Object?>{'id': id},
    decodeData: CatalogItem.fromWire,
  );
  _check(
    retryableMutationOp.isIdempotent,
    'retryable override makes mutation idempotent',
  );

  const subOp = GraphqlOperation<int, CatalogItem>(
    document: 'subscription Watch { watch { id name priceCents } }',
    kind: GraphqlOperationKind.subscription,
    decodeData: CatalogItem.fromWire,
  );
  _check(!subOp.isIdempotent, 'subscription is non-idempotent by default');
  var threwArgError = false;
  try {
    subOp.encode(42);
  } on ArgumentError {
    threwArgError = true;
  }
  _check(
    threwArgError,
    'non-map variable without encodeVariables throws ArgumentError',
  );

  // Zorphy wire archetype 1: GraphqlSourceLocation
  const loc = GraphqlSourceLocation(line: 2, column: 14);
  final locWire = loc.toWire();
  final locDecoded = GraphqlSourceLocation.fromWire(
    locWire,
    mode: ZorphyWireMode.strict,
  ).getOrThrow();
  _checkEquals(locDecoded, loc, 'GraphqlSourceLocation lossless round-trip');
  _checkEquals(
    loc.copyWith(column: 99).column,
    99,
    'GraphqlSourceLocation copyWith',
  );

  // Zorphy wire archetype 2: GraphqlError
  const err = GraphqlError(
    message: 'Not allowed',
    path: <Object?>['item', 'priceCents'],
    locations: <GraphqlSourceLocation>[loc],
    extensions: <String, Object?>{'code': 'FORBIDDEN'},
  );
  _checkEquals(err.code, 'FORBIDDEN', 'GraphqlErrorX.code getter');
  final errDecoded = GraphqlError.fromWire(
    err.toWire(),
    mode: ZorphyWireMode.strict,
  ).getOrThrow();
  _checkEquals(errDecoded, err, 'GraphqlError lossless round-trip');
  _check(
    GraphqlError.fromWire(const <String, Object?>{
      'message': 'bad',
      'locations': 'not-a-list',
    }) is BoundaryErr<GraphqlError>,
    'malformed GraphqlError locations yields BoundaryErr',
  );
  _check(
    GraphqlError.fromWire(const <String, Object?>{
      'message': 'bad',
      'extensions': 123,
    }) is BoundaryErr<GraphqlError>,
    'malformed GraphqlError extensions yields BoundaryErr',
  );

  // Zorphy wire archetype 3: GraphqlUpload
  const upload = GraphqlUpload(
    path: 'variables.file',
    bytes: <int>[1, 2, 3, 4],
    filename: 'spec.bin',
  );
  final uploadDecoded = GraphqlUpload.fromWire(
    upload.toWire(),
    mode: ZorphyWireMode.strict,
  ).getOrThrow();
  _checkEquals(uploadDecoded, upload, 'GraphqlUpload lossless round-trip');

  // Zorphy wire archetype 4: GraphqlRequest (incl. nullable copyWith clearing)
  const req = GraphqlRequest(
    document: 'query Item { item { id } }',
    operationName: 'Item',
    variables: <String, Object?>{'id': 'p1'},
    extensions: <String, Object?>{'trace': true},
    headers: <String, String>{'x-client': 'example'},
    uploads: <GraphqlUpload>[upload],
  );
  final reqWire = req.toWire();
  _checkEquals(
    reqWire['query'],
    req.document,
    'GraphqlRequest wireName maps document to query',
  );
  _check(
    !reqWire.containsKey('headers') && !reqWire.containsKey('uploads'),
    'transport metadata excluded from wire payload',
  );
  final reqDecoded = GraphqlRequest.fromWire(
    reqWire,
    mode: ZorphyWireMode.strict,
  ).getOrThrow();
  _checkEquals(
    reqDecoded.document,
    req.document,
    'GraphqlRequest document round-trip',
  );
  _checkEquals(
    reqDecoded.operationName,
    'Item',
    'GraphqlRequest operationName round-trip',
  );
  _checkEquals(
    req.copyWith(variables: const <String, Object?>{}).operationName,
    'Item',
    'omitting operationName in copyWith keeps it',
  );
  _checkEquals(
    req.copyWith(operationName: null).operationName,
    null,
    'copyWith(operationName: null) clears nullable field',
  );
  _checkEquals(
    GraphqlRequest.lenses.operationName.get(req),
    'Item',
    'Zorphy companion lens reads field',
  );

  // Zorphy wire archetype 5: GraphqlWireResponse
  const wireResp = GraphqlWireResponse(
    data: <String, Object?>{
      'item': <String, Object?>{
        'id': 'p1',
        'name': 'Widget',
        'priceCents': 1250,
      },
    },
    errors: <GraphqlError>[err],
    extensions: <String, Object?>{'durationMs': 4},
    headers: <String, String>{'x-req': '1'},
    statusCode: 200,
  );
  _check(wireResp.hasErrors, 'GraphqlWireResponseX.hasErrors');
  final wireRespDecoded = GraphqlWireResponse.fromWire(
    wireResp.toWire(),
    mode: ZorphyWireMode.strict,
  ).getOrThrow();
  _checkEquals(
    wireRespDecoded.data?['item'],
    wireResp.data?['item'],
    'GraphqlWireResponse data round-trip',
  );
  _checkEquals(
    wireRespDecoded.errors.single,
    err,
    'GraphqlWireResponse errors round-trip',
  );

  // GraphqlResponseEnvelope.cast<T>()
  const rawEnvelope = GraphqlResponseEnvelope<Object?>(
    data: <String, Object?>{'ok': true},
    errors: <GraphqlError>[err],
    extensions: <String, Object?>{'traceId': 't1'},
    headers: <String, String>{'x-version': '1'},
    statusCode: 206,
  );
  final castEnvelope = rawEnvelope.cast<Map<String, Object?>>();
  _checkEquals(castEnvelope.data?['ok'], true, 'cast preserves data');
  _checkEquals(castEnvelope.errors.single, err, 'cast preserves errors');
  _checkEquals(
    castEnvelope.extensions['traceId'],
    't1',
    'cast preserves extensions',
  );
  _checkEquals(
    castEnvelope.headers['x-version'],
    '1',
    'cast preserves headers',
  );
  _checkEquals(castEnvelope.statusCode, 206, 'cast preserves statusCode');
  _check(castEnvelope.hasErrors, 'envelope hasErrors');

  // GraphqlOperation.decodeData boundary check.
  final validItem = queryOp.decodeData(wireResp.data!);
  _check(
    validItem is BoundaryOk<CatalogItem>,
    'valid wire decodes CatalogItem',
  );
  final invalidItem = queryOp.decodeData(const <String, Object?>{
    'item': <String, Object?>{'id': 'p1', 'name': 123, 'priceCents': 'nope'},
  });
  _check(
    invalidItem is BoundaryErr<CatalogItem>,
    'invalid wire yields BoundaryErr instead of TypeError',
  );

  _pass(
    'REQ-01',
    'Typed operations & 5 Zorphy wire model round-trips + boundary validation',
  );
}

// ---------------------------------------------------------------------------
// REQ-02: HTTP Transport, Cancellation, Headers & Failure Mapping
// ---------------------------------------------------------------------------
Future<void> _runReq02() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final mode = request.uri.queryParameters['mode'] ?? 'ok';
    await request.drain<void>();
    switch (mode) {
      case 'ok':
        request.response.statusCode = 200;
        request.response.headers.set('content-type', 'application/json');
        request.response.headers.set('x-custom', 'from-server');
        request.response.write(
          jsonEncode(<String, Object?>{
            'data': <String, Object?>{'hello': 'world'},
            'extensions': <String, Object?>{'cost': 3},
          }),
        );
      case 'partial':
        request.response.statusCode = 200;
        request.response.headers.set('content-type', 'application/json');
        request.response.write(
          jsonEncode(<String, Object?>{
            'data': <String, Object?>{'hello': 'partial'},
            'errors': <Object?>[
              <String, Object?>{
                'message': 'Field restricted',
                'extensions': <String, Object?>{'code': 'FORBIDDEN'},
              },
            ],
          }),
        );
      case '401':
        request.response.statusCode = 401;
        request.response.write('unauthorized');
      case '403':
        request.response.statusCode = 403;
        request.response.write('forbidden');
      case '429':
        request.response.statusCode = 429;
        request.response.headers.set('retry-after', '7');
        request.response.write('too many requests');
      case '500':
        request.response.statusCode = 500;
        request.response.write('server boom');
      case '400-auth':
        request.response.statusCode = 400;
        request.response.write(
          jsonEncode(<String, Object?>{
            'errors': <Object?>[
              <String, Object?>{
                'message': 'token expired',
                'extensions': <String, Object?>{'code': 'UNAUTHENTICATED'},
              },
            ],
          }),
        );
      case 'malformed':
        request.response.statusCode = 200;
        request.response.write('{not-valid-json');
      case 'list':
        request.response.statusCode = 200;
        request.response.write('[1, 2, 3]');
      case 'slow':
        await Future<void>.delayed(const Duration(seconds: 5));
        request.response.statusCode = 200;
        request.response.write('{"data":{"late":true}}');
      case 'reset':
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
    }
    await request.response.close();
  });

  try {
    Uri endpoint(String mode) =>
        Uri.parse('http://127.0.0.1:${server.port}/graphql?mode=$mode');

    final okTransport = HttpGraphqlTransport(
      endpoint: endpoint('ok'),
      defaultHeaders: const <String, String>{'x-default': 'yes'},
    );
    final okResult = await okTransport.send(
      const GraphqlRequest(document: 'query { hello }'),
      context: ZfaContext.root(),
    );
    final okWire = okResult.valueOrNull!;
    _checkEquals(okWire.data?['hello'], 'world', 'HTTP data preserved');
    _checkEquals(okWire.extensions['cost'], 3, 'HTTP extensions preserved');
    _checkEquals(okWire.statusCode, 200, 'HTTP status preserved');
    _checkEquals(
      okWire.headers['x-custom'],
      'from-server',
      'HTTP response header preserved',
    );

    // HttpGraphqlTransport.subscribe returns Err(UnexpectedFailure).
    final subEvent = await okTransport
        .subscribe(
          const GraphqlRequest(document: 'subscription { x }'),
          context: ZfaContext.root(),
        )
        .single;
    _check(
      subEvent.errorOrNull is UnexpectedFailure,
      'HTTP transport rejects subscriptions with typed UnexpectedFailure',
    );
    await okTransport.close();
    await okTransport.close(); // idempotent
    _check(okTransport.isClosed, 'HTTP transport reports closed');
    final afterClose = await okTransport.send(
      const GraphqlRequest(document: 'query { hello }'),
      context: ZfaContext.root(),
    );
    _check(
      afterClose.errorOrNull is UnexpectedFailure,
      'send after close returns typed UnexpectedFailure',
    );

    // Partial response retains both data and errors.
    final GraphqlTransport partialTransport = HttpGraphqlTransport(
      endpoint: endpoint('partial'),
    );
    final partialWire = (await partialTransport.send(
      const GraphqlRequest(document: 'query { hello }'),
      context: ZfaContext.root(),
    )).valueOrNull!;
    _checkEquals(partialWire.data?['hello'], 'partial', 'partial data kept');
    _checkEquals(
      partialWire.errors.single.code,
      'FORBIDDEN',
      'partial errors kept',
    );
    await partialTransport.close();

    // Status code failure mapping via loopback server.
    final statusCases = <String, bool Function(AppFailure)>{
      '401': (f) => f is UnauthenticatedFailure,
      '403': (f) => f is PolicyDeniedFailure,
      '429': (f) => f is RateLimitFailure && f.retryAfter?.inSeconds == 7,
      '500': (f) => f is NetworkFailure && f.statusCode == 500,
      '400-auth': (f) => f is UnauthenticatedFailure,
      'malformed': (f) => f is NetworkFailure,
      'list': (f) => f is NetworkFailure,
      'reset': (f) => f is NetworkFailure,
    };
    for (final entry in statusCases.entries) {
      final t = HttpGraphqlTransport(endpoint: endpoint(entry.key));
      final res = await t.send(
        const GraphqlRequest(document: 'query { hello }'),
        context: ZfaContext.root(),
      );
      await t.close();
      final failure = res.errorOrNull;
      _check(
        failure != null && entry.value(failure),
        'mode=${entry.key} mapped to expected AppFailure (got $failure)',
      );
    }

    // Direct GraphqlFailureMapper probes.
    _check(
      GraphqlFailureMapper.fromHttpStatus(404) is NotFoundFailure,
      '404 -> NotFoundFailure',
    );
    _check(
      GraphqlFailureMapper.fromHttpStatus(408) is TimeoutFailure,
      '408 -> TimeoutFailure',
    );
    _check(
      GraphqlFailureMapper.fromHttpStatus(409) is ConflictFailure,
      '409 -> ConflictFailure',
    );
    _check(
      GraphqlFailureMapper.fromHttpStatus(400) is UnexpectedFailure,
      '400 -> UnexpectedFailure',
    );
    _check(
      GraphqlFailureMapper.fromGraphqlErrors(const <GraphqlError>[
        GraphqlError(
          message: 'bad input',
          extensions: <String, Object?>{'code': 'BAD_USER_INPUT'},
        ),
      ]) is UnexpectedFailure,
      'BAD_USER_INPUT -> UnexpectedFailure',
    );
    _check(
      GraphqlFailureMapper.fromGraphqlErrors(const <GraphqlError>[
        GraphqlError(
          message: 'slow down',
          extensions: <String, Object?>{'code': 'RATE_LIMITED'},
        ),
      ]) is RateLimitFailure,
      'RATE_LIMITED -> RateLimitFailure',
    );
    _check(
      GraphqlFailureMapper.fromException(const SocketException('refused'))
          is NetworkFailure,
      'SocketException -> NetworkFailure',
    );
    _checkEquals(
      GraphqlFailureMapper.retryAfter(const <String, String>{
        'Retry-After': '12',
      }),
      const Duration(seconds: 12),
      'retryAfter parses seconds',
    );
    _checkEquals(
      GraphqlFailureMapper.retryAfter(const <String, String>{
        'Retry-After': 'Sun, 06 Nov 1994 08:49:37 GMT',
      }),
      Duration.zero,
      'retryAfter clamps past HTTP-date to zero',
    );

    // Pre-cancelled context & mid-flight cancel.
    final slowTransport = HttpGraphqlTransport(endpoint: endpoint('slow'));
    final preCancelled = CancellationToken()..cancel();
    final preResult = await slowTransport.send(
      const GraphqlRequest(document: 'query { late }'),
      context: ZfaContext.root(cancellation: preCancelled),
    );
    _check(
      preResult.errorOrNull is CancelledFailure,
      'pre-cancelled context returns CancelledFailure',
    );

    final midToken = CancellationToken();
    Timer(const Duration(milliseconds: 80), midToken.cancel);
    final midResult = await slowTransport.send(
      const GraphqlRequest(document: 'query { late }'),
      context: ZfaContext.root(cancellation: midToken),
    );
    _check(
      midResult.errorOrNull is CancelledFailure,
      'mid-flight cancel aborts and returns CancelledFailure',
    );

    // Expired deadline context.
    final deadlineCtx = ZfaContext.root(
      deadline: DateTime.now().add(const Duration(milliseconds: 80)),
    );
    final deadlineResult = await slowTransport.send(
      const GraphqlRequest(document: 'query { late }'),
      context: deadlineCtx,
    );
    _check(
      deadlineResult.errorOrNull is TimeoutFailure,
      'deadline expiry aborts and returns TimeoutFailure',
    );
    await slowTransport.close();

    _pass(
      'REQ-02',
      'HTTP transport, partial responses, cancellation, deadlines & failure mapping',
    );
  } finally {
    await server.close(force: true);
  }
}

// ---------------------------------------------------------------------------
// REQ-03: Automatic Persisted Queries (APQ) & Multipart File Uploads
// ---------------------------------------------------------------------------
Future<void> _runReq03() async {
  // Known FIPS 180-4 SHA-256 vector.
  _checkEquals(
    GraphqlPersistedQuery.sha256Hex('abc'),
    'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    'SHA-256 matches FIPS 180-4 vector',
  );

  final apqCache = <String, String>{};
  final apqPayloads = <Map<String, Object?>>[];
  String? lastMultipartContentType;
  String? lastMultipartBody;

  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final ct = request.headers.contentType?.toString() ?? '';
    final bytes = await request.fold<List<int>>(
      <int>[],
      (acc, chunk) => acc..addAll(chunk),
    );
    final rawBody = utf8.decode(bytes);
    if (ct.startsWith('multipart/form-data')) {
      lastMultipartContentType = ct;
      lastMultipartBody = rawBody;
      request.response.statusCode = 200;
      request.response.headers.set('content-type', 'application/json');
      request.response.write('{"data":{"uploaded":true}}');
      await request.response.close();
      return;
    }

    final payload = (jsonDecode(rawBody) as Map).cast<String, Object?>();
    apqPayloads.add(payload);
    final ext = (payload['extensions'] as Map?)?.cast<String, Object?>();
    final pq = (ext?['persistedQuery'] as Map?)?.cast<String, Object?>();
    final hash = pq?['sha256Hash'] as String?;
    final query = payload['query'] as String?;
    final mode = request.uri.queryParameters['mode'];

    request.response.headers.set('content-type', 'application/json');
    if (hash != null && query == null && !apqCache.containsKey(hash)) {
      if (mode == 'http400') {
        request.response.statusCode = 400;
      } else {
        request.response.statusCode = 200;
      }
      final code = mode == 'unsupported'
          ? 'PERSISTED_QUERY_NOT_SUPPORTED'
          : 'PERSISTED_QUERY_NOT_FOUND';
      request.response.write(
        jsonEncode(<String, Object?>{
          'errors': <Object?>[
            <String, Object?>{
              'message': code == 'PERSISTED_QUERY_NOT_FOUND'
                  ? 'PersistedQueryNotFound'
                  : 'PersistedQueryNotSupported',
              'extensions': <String, Object?>{'code': code},
            },
          ],
        }),
      );
    } else {
      if (hash != null && query != null) {
        apqCache[hash] = query;
      }
      request.response.statusCode = 200;
      request.response.write(
        jsonEncode(<String, Object?>{
          'data': <String, Object?>{'cached': query == null},
        }),
      );
    }
    await request.response.close();
  });

  try {
    const doc = 'query Ping { ping }';
    final expectedHash = GraphqlPersistedQuery.sha256Hex(doc);
    final transport = HttpGraphqlTransport(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/graphql'),
      persistedQueries: true,
    );

    // 1. First APQ call: hash-only miss -> retry with full query.
    final first = (await transport.send(
      const GraphqlRequest(document: doc),
      context: ZfaContext.root(),
    )).valueOrNull!;
    _checkEquals(apqPayloads.length, 2, 'APQ miss performs 2 HTTP round-trips');
    _check(
      !apqPayloads[0].containsKey('query'),
      'first APQ attempt omits query text',
    );
    _checkEquals(
      ((apqPayloads[0]['extensions']! as Map)['persistedQuery']!
          as Map)['sha256Hash'],
      expectedHash,
      'first APQ attempt sends SHA-256 hash',
    );
    _checkEquals(
      apqPayloads[1]['query'],
      doc,
      'second APQ attempt registers full query document',
    );
    _checkEquals(first.data?['cached'], false, 'first APQ call registered doc');

    // 2. Second APQ call: hits cache in 1 round-trip.
    apqPayloads.clear();
    final second = (await transport.send(
      const GraphqlRequest(document: doc),
      context: ZfaContext.root(),
    )).valueOrNull!;
    _checkEquals(apqPayloads.length, 1, 'cached APQ hit uses 1 round-trip');
    _check(!apqPayloads[0].containsKey('query'), 'cached hit omits query text');
    _checkEquals(second.data?['cached'], true, 'second APQ call hit cache');
    await transport.close();

    // 3. HTTP 400 PersistedQueryNotFound & PersistedQueryNotSupported fallback.
    for (final mode in <String>['http400', 'unsupported']) {
      apqCache.clear();
      apqPayloads.clear();
      final t = HttpGraphqlTransport(
        endpoint: Uri.parse(
          'http://127.0.0.1:${server.port}/graphql?mode=$mode',
        ),
        persistedQueries: true,
      );
      final res = await t.send(
        const GraphqlRequest(document: doc),
        context: ZfaContext.root(),
      );
      await t.close();
      _check(res.isOk, 'APQ $mode retries cleanly and succeeds');
      _checkEquals(apqPayloads.length, 2, 'APQ $mode performed fallback retry');
    }

    // 4. Multipart file upload (top-level + nested variable paths).
    final uploadTransport = HttpGraphqlTransport(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/graphql'),
    );
    final uploadResult = await uploadTransport.send(
      const GraphqlRequest(
        document: r'mutation Upload($file: Upload!, $input: UploadInput!) { uploaded }',
        kind: GraphqlOperationKind.mutation,
        variables: <String, Object?>{
          'file': null,
          'input': <String, Object?>{
            'attachments': <Object?>[null],
          },
        },
        uploads: <GraphqlUpload>[
          GraphqlUpload(
            path: 'variables.file',
            bytes: <int>[65, 66, 67], // "ABC"
            filename: 'alpha.txt',
          ),
          GraphqlUpload(
            path: 'variables.input.attachments.0',
            bytes: <int>[88, 89, 90], // "XYZ"
            filename: 'beta.txt',
          ),
        ],
      ),
      context: ZfaContext.root(),
    );
    await uploadTransport.close();
    _check(uploadResult.isOk, 'multipart upload succeeded');
    _check(
      lastMultipartContentType?.startsWith('multipart/form-data') ?? false,
      'multipart/form-data content-type sent',
    );
    final body = lastMultipartBody ?? '';
    _check(body.contains('name="operations"'), 'operations field present');
    _check(body.contains('name="map"'), 'map field present');
    _check(
      body.contains('"0":["variables.file"]') &&
          body.contains('"1":["variables.input.attachments.0"]'),
      'map links both top-level and nested upload paths',
    );
    _check(
      body.contains('filename="alpha.txt"') && body.contains('ABC'),
      'first uploaded file name & bytes intact',
    );
    _check(
      body.contains('filename="beta.txt"') && body.contains('XYZ'),
      'second uploaded file name & bytes intact',
    );

    _pass(
      'REQ-03',
      'APQ hash-first + fallback retry & RFC multipart upload verified',
    );
  } finally {
    await server.close(force: true);
  }
}

// ---------------------------------------------------------------------------
// REQ-04: WebSocket Transport (graphql-transport-ws), Reconnect & Re-Subscribe
// ---------------------------------------------------------------------------
Future<void> _runReq04() async {
  // Part A: Real loopback HttpServer upgrading to graphql-transport-ws.
  var connectionCount = 0;
  var pongReceived = false;
  var completeReceived = false;
  final receivedProtocols = <String?>[];
  final receivedInitTokens = <Object?>[];
  final subscribedIds = <String>[];
  WebSocket? activeServerSocket;

  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    receivedProtocols.add(request.headers.value('sec-websocket-protocol'));
    final socket = await WebSocketTransformer.upgrade(
      request,
      protocolSelector: (protocols) =>
          protocols.contains('graphql-transport-ws')
          ? 'graphql-transport-ws'
          : null,
    );
    connectionCount++;
    final thisConnection = connectionCount;
    activeServerSocket = socket;

    socket.listen((raw) {
      final msg = (jsonDecode(raw as String) as Map).cast<String, Object?>();
      final type = msg['type'] as String?;
      switch (type) {
        case 'connection_init':
          final payload = (msg['payload'] as Map?)?.cast<String, Object?>();
          receivedInitTokens.add(payload?['token']);
          socket.add(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
          socket.add(jsonEncode(<String, Object?>{'type': 'ping'}));
        case 'pong':
          pongReceived = true;
        case 'subscribe':
          final id = msg['id']! as String;
          subscribedIds.add(id);
          final payload = (msg['payload'] as Map).cast<String, Object?>();
          final doc = payload['query']! as String;
          if (doc.contains('unaryQuery')) {
            socket.add(
              jsonEncode(<String, Object?>{
                'id': id,
                'type': 'next',
                'payload': <String, Object?>{
                  'data': <String, Object?>{'value': 99},
                },
              }),
            );
          } else if (doc.contains('errorSub')) {
            socket.add(
              jsonEncode(<String, Object?>{
                'id': id,
                'type': 'error',
                'payload': <Object?>[
                  <String, Object?>{
                    'message': 'denied',
                    'extensions': <String, Object?>{'code': 'FORBIDDEN'},
                  },
                ],
              }),
            );
          } else if (doc.contains('liveTicks')) {
            if (thisConnection == 1) {
              socket.add(
                jsonEncode(<String, Object?>{
                  'id': id,
                  'type': 'next',
                  'payload': <String, Object?>{
                    'data': <String, Object?>{'tick': 1},
                  },
                }),
              );
            } else {
              socket.add(
                jsonEncode(<String, Object?>{
                  'id': id,
                  'type': 'next',
                  'payload': <String, Object?>{
                    'data': <String, Object?>{'tick': 2},
                  },
                }),
              );
            }
          }
        case 'complete':
          completeReceived = true;
      }
    }, onDone: socket.close);
  });

  try {
    var tokenSeq = 0;
    final wsUri = Uri.parse('ws://127.0.0.1:${server.port}/graphql');
    GraphqlWebSocket connector(Uri endpoint) => WebSocketChannelGraphqlSocket(
      WebSocketChannel.connect(
        endpoint,
        protocols: const <String>['graphql-transport-ws'],
      ),
    );
    final transport = WsGraphqlTransport(
      endpoint: wsUri,
      reconnectBackoff: const Duration(milliseconds: 20),
      maxReconnectAttempts: 3,
      connectionParamsProvider: () async {
        tokenSeq++;
        return <String, Object?>{'token': 'ws-token-$tokenSeq'};
      },
      connector: connector,
    );

    // Unary query over WS.
    final unaryRes = await transport.send(
      const GraphqlRequest(document: 'query { unaryQuery }'),
      context: ZfaContext.root(),
    );
    _checkEquals(unaryRes.valueOrNull?.data?['value'], 99, 'WS unary query');
    _checkEquals(
      receivedProtocols.first,
      'graphql-transport-ws',
      'subprotocol negotiated',
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    _check(pongReceived, 'client replied pong to server ping');

    // Subscription error frame -> typed AppFailure.
    final errEvent = await transport
        .subscribe(
          const GraphqlRequest(document: 'subscription { errorSub }'),
          context: ZfaContext.root(),
        )
        .first;
    _check(
      errEvent.errorOrNull is PolicyDeniedFailure,
      'WS error frame mapped to PolicyDeniedFailure',
    );

    // Live subscription -> receive tick 1 -> drop socket -> reconnect + tick 2 -> cancel emits complete.
    final ticks = <int>[];
    final tick1Done = Completer<void>();
    final tick2Done = Completer<void>();
    final sub = transport
        .subscribe(
          const GraphqlRequest(document: 'subscription { liveTicks }'),
          context: ZfaContext.root(),
        )
        .listen((result) {
          final tick = result.valueOrNull?.data?['tick'] as int?;
          if (tick != null) {
            ticks.add(tick);
            if (tick == 1 && !tick1Done.isCompleted) tick1Done.complete();
            if (tick == 2 && !tick2Done.isCompleted) tick2Done.complete();
          }
        });

    await tick1Done.future.timeout(const Duration(seconds: 3));
    // Force-close server socket to trigger reconnect & re-subscribe.
    await activeServerSocket!.close();
    await tick2Done.future.timeout(const Duration(seconds: 3));
    _checkEquals(ticks.length, 2, 'received both ticks across reconnect');
    _checkEquals(ticks[0], 1, 'tick 1 before drop');
    _checkEquals(ticks[1], 2, 'tick 2 after reconnect');
    _check(
      receivedInitTokens.length >= 2 && receivedInitTokens[1] == 'ws-token-2',
      'connectionParamsProvider rotated token on reconnect',
    );

    await sub.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    _check(completeReceived, 'cancelling subscription emits complete frame');

    await transport.close();
    _check(transport.isClosed, 'WS transport reports closed');
    _checkEquals(
      transport.activeSubscriptionCount,
      0,
      'zero active subscriptions after close',
    );

    // Part B: Custom in-memory GraphqlWebSocket seam + ZfaVirtualClock.
    final virtualClock = ZfaVirtualClock(42);
    final fakeSocket = _InMemoryGraphqlSocket();
    final fakeTransport = WsGraphqlTransport(
      endpoint: Uri.parse('wss://offline.local/graphql'),
      clock: virtualClock,
      connector: (_) => fakeSocket,
    );
    final pendingUnary = fakeTransport.send(
      const GraphqlRequest(document: 'query { ok }'),
      context: ZfaContext.root(),
    );
    await Future<void>.delayed(Duration.zero);
    fakeSocket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
    await Future<void>.delayed(Duration.zero);
    final subFrame = fakeSocket.sentFrames.singleWhere(
      (f) => f['type'] == 'subscribe',
    );
    fakeSocket.emit(
      jsonEncode(<String, Object?>{
        'id': subFrame['id'],
        'type': 'next',
        'payload': <String, Object?>{
          'data': <String, Object?>{'ok': true},
        },
      }),
    );
    final fakeRes = await pendingUnary;
    _checkEquals(fakeRes.valueOrNull?.data?['ok'], true, 'fake socket seam ok');
    await fakeTransport.close();

    _pass(
      'REQ-04',
      'WebSocket transport handshake, ping/pong, error frame, reconnect & cancel',
    );
  } finally {
    await activeServerSocket?.close();
    await server.close(force: true);
  }
}

final class _InMemoryGraphqlSocket implements GraphqlWebSocket {
  final StreamController<Object?> _incoming = StreamController<Object?>();
  final List<Map<String, Object?>> sentFrames = <Map<String, Object?>>[];

  @override
  Future<void> get ready => Future<void>.value();

  @override
  Stream<Object?> get messages => _incoming.stream;

  @override
  void send(Object? message) {
    sentFrames.add(
      (jsonDecode(message! as String) as Map).cast<String, Object?>(),
    );
  }

  void emit(Object? raw) {
    if (!_incoming.isClosed) _incoming.add(raw);
  }

  @override
  Future<void> close() => _incoming.close();
}

// ---------------------------------------------------------------------------
// REQ-05: Interceptor Chain Composition
// ---------------------------------------------------------------------------
final class _RecordingSink implements GraphqlTelemetrySink {
  final List<
    (GraphqlTelemetryEvent, String?, GraphqlOperationKind, AppFailure?)
  >
  events =
      <(GraphqlTelemetryEvent, String?, GraphqlOperationKind, AppFailure?)>[];

  @override
  void onEvent(
    GraphqlTelemetryEvent event,
    GraphqlRequest request,
    ZfaContext context, {
    AppFailure? failure,
  }) {
    events.add((event, request.operationName, request.kind, failure));
  }
}

final class _OrderInterceptor extends GraphqlInterceptor {
  _OrderInterceptor(this.label, this.log);

  final String label;
  final List<String> log;

  @override
  Future<GraphqlRequest> interceptRequest(
    GraphqlRequest request,
    ZfaContext context,
  ) async {
    log.add('shape:$label');
    return request;
  }

  @override
  Future<Result<GraphqlWireResponse, AppFailure>> intercept(
    GraphqlRequest input,
    ZfaContext context,
    ZfaNext<GraphqlRequest, GraphqlWireResponse> next,
  ) async {
    log.add('before:$label');
    final result = await next(await interceptRequest(input, context), context);
    log.add('after:$label');
    return result;
  }
}

Future<void> _runReq05() async {
  String? currentToken = 'tok-1';
  final orderLog = <String>[];
  final sink = _RecordingSink();
  final vClock = ZfaVirtualClock(7);

  final chain = GraphqlInterceptorChain(
    interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
      _OrderInterceptor('outer', orderLog),
      HeaderInterceptor(
        headers: (_) => const <String, String>{'x-locale': 'en-US'},
      ),
      AuthTokenInterceptor(
        token: () async => currentToken,
        onUnauthenticated: () async {
          currentToken = 'tok-renewed';
          return true;
        },
      ),
      TelemetryInterceptor(sink: sink),
      IdempotentRetryInterceptor(
        maxAttempts: 3,
        backoff: const Duration(milliseconds: 50),
        clock: vClock,
      ),
      _OrderInterceptor('inner', orderLog),
    ],
  );

  // (a) Query fails once transiently then succeeds on attempt 2.
  var queryAttempts = 0;
  final queryHeadersSeen = <Map<String, String>>[];
  final queryResult = await chain.run(
    const GraphqlRequest(
      document: 'query GetItem { item { id } }',
      operationName: 'GetItem',
      kind: GraphqlOperationKind.query,
      idempotent: true,
    ),
    ZfaContext.root(clock: vClock),
    handler: (req, _) async {
      queryAttempts++;
      queryHeadersSeen.add(req.headers);
      if (queryAttempts == 1) {
        return const Err(NetworkFailure(message: 'transient glitch'));
      }
      return const Ok(GraphqlWireResponse(data: <String, Object?>{'ok': true}));
    },
  );
  _check(queryResult.isOk, 'query retries transient failure and succeeds');
  _checkEquals(queryAttempts, 2, 'query executed twice');
  _checkEquals(
    queryHeadersSeen.first['x-locale'],
    'en-US',
    'HeaderInterceptor injected x-locale',
  );
  _checkEquals(
    queryHeadersSeen.first['authorization'],
    'Bearer tok-1',
    'AuthTokenInterceptor injected initial token',
  );
  _checkEquals(orderLog.take(4).toList(), <String>[
    'before:outer',
    'shape:outer',
    'before:inner',
    'shape:inner',
  ], 'outermost-first interceptor execution order');
  _checkEquals(sink.events.map((e) => e.$1).toList(), <GraphqlTelemetryEvent>[
    GraphqlTelemetryEvent.start,
    GraphqlTelemetryEvent.success,
  ], 'TelemetryInterceptor recorded start & success');
  _checkEquals(sink.events.first.$2, 'GetItem', 'telemetry operation name');
  _checkEquals(
    sink.events.first.$3,
    GraphqlOperationKind.query,
    'telemetry operation kind',
  );

  // (b) Mutation fails transiently -> must NOT retry.
  var mutationAttempts = 0;
  final mutationResult = await chain.run(
    const GraphqlRequest(
      document: 'mutation CreateItem { create }',
      operationName: 'CreateItem',
      kind: GraphqlOperationKind.mutation,
      idempotent: false,
    ),
    ZfaContext.root(clock: vClock),
    handler: (req, _) async {
      mutationAttempts++;
      return const Err(NetworkFailure(message: 'timeout'));
    },
  );
  _check(mutationResult.errorOrNull is NetworkFailure, 'mutation returns Err');
  _checkEquals(mutationAttempts, 1, 'mutation is never retried');

  // (c) Dynamic token rotation & null/empty token handling.
  currentToken = null;
  final shapedNull = await chain.shape(
    const GraphqlRequest(document: 'subscription { s }'),
    ZfaContext.root(),
  );
  _check(
    !shapedNull.headers.containsKey('authorization'),
    'null token does not stamp Bearer null',
  );
  currentToken = '';
  final shapedEmpty = await chain.shape(
    const GraphqlRequest(document: 'subscription { s }'),
    ZfaContext.root(),
  );
  _check(
    !shapedEmpty.headers.containsKey('authorization'),
    'empty token does not stamp empty Bearer header',
  );

  // (d) Unauthenticated renewal flow.
  currentToken = 'expired';
  final authHeaders = <String?>[];
  final renewedRes = await chain.run(
    const GraphqlRequest(document: 'query Me { me }', operationName: 'Me'),
    ZfaContext.root(clock: vClock),
    handler: (req, _) async {
      final header = req.headers['authorization'];
      authHeaders.add(header);
      if (header == 'Bearer expired') {
        return const Err(UnauthenticatedFailure(message: 'expired'));
      }
      return const Ok(GraphqlWireResponse(data: <String, Object?>{'me': 'ok'}));
    },
  );
  _check(renewedRes.isOk, 'token renewal succeeded');
  _checkEquals(authHeaders, <String?>[
    'Bearer expired',
    'Bearer tok-renewed',
  ], 'AuthTokenInterceptor retried with renewed token');

  // (e) Non-retryable failure is not retried by IdempotentRetryInterceptor.
  var policyAttempts = 0;
  final policyRes = await chain.run(
    const GraphqlRequest(document: 'query Secret { s }', idempotent: true),
    ZfaContext.root(clock: vClock),
    handler: (_, _) async {
      policyAttempts++;
      return const Err(PolicyDeniedFailure(message: 'nope'));
    },
  );
  _check(
    policyRes.errorOrNull is PolicyDeniedFailure,
    'non-retryable error returned directly',
  );
  _checkEquals(policyAttempts, 1, 'non-retryable failure not retried');

  _pass(
    'REQ-05',
    'Interceptor chain order, headers, auth rotation, idempotent retry & telemetry',
  );
}

// ---------------------------------------------------------------------------
// REQ-06: GraphqlClient, GraphqlPort & GraphqlModule Lifecycle
// ---------------------------------------------------------------------------
final class _ContextCapturingInterceptor extends GraphqlInterceptor {
  const _ContextCapturingInterceptor(this.onContext);

  final void Function(ZfaContext context) onContext;

  @override
  Future<Result<GraphqlWireResponse, AppFailure>> intercept(
    GraphqlRequest input,
    ZfaContext context,
    ZfaNext<GraphqlRequest, GraphqlWireResponse> next,
  ) {
    onContext(context);
    return next(input, context);
  }
}

ZorphyBoundaryResult<CatalogItem> _decodeNestedItem(
  Map<String, Object?> data,
) => CatalogItem.fromWire(data['item']! as Map<String, Object?>);

Future<void> _runReq06() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    await request.drain<void>();
    request.response.statusCode = 200;
    request.response.headers.set('content-type', 'application/json');
    request.response.write(
      jsonEncode(<String, Object?>{
        'data': <String, Object?>{
          'item': <String, Object?>{
            'id': 'sku-1',
            'name': 'Kettle',
            'priceCents': 4900,
          },
        },
      }),
    );
    await request.response.close();
  });

  try {
    final httpTransport = HttpGraphqlTransport(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/graphql'),
    );
    ZfaContext? capturedContext;
    final ctxProbe = _ContextCapturingInterceptor((ctx) {
      capturedContext = ctx;
    });
    final module = GraphqlModule(
      transport: httpTransport,
      interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
        ctxProbe,
        HeaderInterceptor(
          headers: (_) => const <String, String>{'x-module': 'graphql'},
        ),
      ],
    );
    _checkEquals(module.id, 'zuraffa_graphql', 'module id');
    _check(module.dependsOn.isEmpty, 'module has no dependencies');
    _check(
      (await module.start(ZfaContext.root())).isOk,
      'module.start returns Ok',
    );

    final GraphqlPort port = module.port;
    _check(port is GraphqlClient, 'module.port is GraphqlClient');

    final itemOp = GraphqlOperation<Map<String, Object?>, CatalogItem>(
      document:
          r'query Item($id: ID!) { item(id: $id) { id name priceCents } }',
      operationName: 'Item',
      decodeData: (data) =>
          CatalogItem.fromWire(data['item']! as Map<String, Object?>),
    );
    final callCtx = ZfaContext.root();
    final execResult = await port.execute(
      itemOp,
      variables: const <String, Object?>{'id': 'sku-1'},
      context: callCtx,
    );
    final item = execResult.valueOrNull!.data!;
    _checkEquals(item.id, 'sku-1', 'typed CatalogItem id decoded');
    _checkEquals(item.name, 'Kettle', 'typed CatalogItem name decoded');
    _checkEquals(item.priceCents, 4900, 'typed CatalogItem price decoded');
    _check(
      identical(capturedContext, callCtx),
      'GraphqlClient forwards ZfaContext through interceptors',
    );

    // GraphqlClient.subscribe applies request-shaping phase (shape) and decodes CatalogItem.
    final wsSocket = _InMemoryGraphqlSocket();
    final wsTransport = WsGraphqlTransport(
      endpoint: Uri.parse('wss://offline.local/graphql'),
      connector: (_) => wsSocket,
    );
    var headerShaped = false;
    String? shapedHeaderSeen;
    final subClient = GraphqlClient(
      transport: wsTransport,
      interceptors: <ZfaMiddleware<GraphqlRequest, GraphqlWireResponse>>[
        HeaderInterceptor(
          headers: (_) {
            headerShaped = true;
            return const <String, String>{'x-sub': 'active'};
          },
        ),
        _ContextCapturingInterceptor((ctx) {
          shapedHeaderSeen = ctx.traceId;
        }),
      ],
    );
    const subItemOp = GraphqlOperation<Map<String, Object?>, CatalogItem>(
      document: 'subscription WatchItem { item { id name priceCents } }',
      operationName: 'WatchItem',
      kind: GraphqlOperationKind.subscription,
      decodeData: _decodeNestedItem,
    );
    final subFuture = subClient.subscribe(subItemOp, context: callCtx).first;
    await Future<void>.delayed(Duration.zero);
    wsSocket.emit(jsonEncode(<String, Object?>{'type': 'connection_ack'}));
    await Future<void>.delayed(Duration.zero);
    final subFrame = wsSocket.sentFrames.singleWhere(
      (f) => f['type'] == 'subscribe',
    );
    wsSocket.emit(
      jsonEncode(<String, Object?>{
        'id': subFrame['id'],
        'type': 'next',
        'payload': <String, Object?>{
          'data': <String, Object?>{
            'item': <String, Object?>{
              'id': 'sku-2',
              'name': 'Mug',
              'priceCents': 1200,
            },
          },
        },
      }),
    );
    final subResult = await subFuture;
    _checkEquals(
      subResult.valueOrNull?.data?.id,
      'sku-2',
      'GraphqlClient.subscribe decoded CatalogItem',
    );
    _check(
      headerShaped,
      'HeaderInterceptor.interceptRequest ran on subscription shape phase',
    );
    _check(
      shapedHeaderSeen == null,
      'subscriptions run interceptRequest (shape), not unary intercept',
    );
    await wsTransport.close();

    // Module stop is idempotent and releases transport.
    await module.stop();
    await module.stop();
    _check(httpTransport.isClosed, 'module.stop closed owned transport');

    var portThrew = false;
    try {
      module.port;
    } on StateError {
      portThrew = true;
    }
    _check(portThrew, 'module.port throws StateError after stop');

    // closeTransportOnStop: false leaves caller-owned transport open.
    final sharedClient = http.Client();
    final sharedTransport = HttpGraphqlTransport(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/graphql'),
      client: sharedClient,
    );
    final borrowingModule = GraphqlModule(
      transport: sharedTransport,
      closeTransportOnStop: false,
    );
    await borrowingModule.start(ZfaContext.root());
    await borrowingModule.stop();
    _check(
      !sharedTransport.isClosed,
      'closeTransportOnStop: false keeps shared transport open',
    );
    await sharedTransport.close();
    sharedClient.close();

    _pass(
      'REQ-06',
      'GraphqlClient, GraphqlPort & GraphqlModule lifecycle verified',
    );
  } finally {
    await server.close(force: true);
  }
}

// ---------------------------------------------------------------------------
// REQ-07: Sync Pull/Push Transport
// ---------------------------------------------------------------------------
Future<void> _runReq07() async {
  final pullOp = GraphqlOperation<String?, ZfaSyncPull<CatalogItem, String>>(
    document: r'query Pull($cursor: String) { pull(cursor: $cursor) }',
    operationName: 'Pull',
    encodeVariables: (cursor) => <String, Object?>{'cursor': cursor},
    decodeData: (data) => BoundaryOk(
      ZfaSyncPull<CatalogItem, String>(
        patches: <String, ZorphyPatch<CatalogItem>>{
          'item-1': CatalogItemPatch(
            name: PatchValue<String>.set(data['name']! as String),
            priceCents: PatchValue<int>.set(data['priceCents']! as int),
          ),
        },
        cursor: data['cursor'] as String?,
      ),
    ),
  );

  final pushOp =
      GraphqlOperation<GraphqlSyncPushVariables<CatalogItem, String>, void>(
        document: r'mutation Push($patches: JSON!, $idempotencyKey: String!) { push }',
        operationName: 'Push',
        kind: GraphqlOperationKind.mutation,
        encodeVariables: (vars) => <String, Object?>{
          'patches': vars.patches.map(
            (key, patch) => MapEntry<String, Object?>(key, patch.toWire()),
          ),
          'idempotencyKey': vars.idempotencyKey,
        },
        decodeData: (_) => const BoundaryOk<void>(null),
      );

  final recordingPull = RecordingGraphqlPort(
    FakeGraphqlPort(
      response: GraphqlResponseEnvelope<Object?>(
        data: ZfaSyncPull<CatalogItem, String>(
          patches: <String, ZorphyPatch<CatalogItem>>{
            'item-1': CatalogItemPatch(
              name: const PatchValue<String>.set('Synced Kettle'),
            ),
          },
          cursor: 'c2',
        ),
      ),
    ),
  );

  final syncTransport = GraphqlSyncTransport<CatalogItem, String>(
    port: recordingPull,
    context: ZfaContext.root,
    pullOperation: pullOp,
    pushOperation: pushOp,
  );

  final pullRes = await syncTransport.remotePatches(cursor: 'c1');
  final pull = pullRes.valueOrNull!;
  _checkEquals(pull.cursor, 'c2', 'sync pull decoded next cursor');
  _checkEquals(
    recordingPull.calls.single.variables['cursor'],
    'c1',
    'sync pull sent cursor variable',
  );

  // Push non-empty batch.
  final recordingPush = RecordingGraphqlPort(FakeGraphqlPort());
  final pushTransport = GraphqlSyncTransport<CatalogItem, String>(
    port: recordingPush,
    context: ZfaContext.root,
    pullOperation: pullOp,
    pushOperation: pushOp,
  );
  const before = CatalogItem.fromTrusted(
    id: 'item-1',
    name: 'Old',
    priceCents: 1000,
  );
  final after = before.copyWith(name: 'New', priceCents: 1500);
  final diffPatch = CatalogItemPatch.diff(before, after);
  final pushRes = await pushTransport.push(<String, ZorphyPatch<CatalogItem>>{
    'item-1': diffPatch,
  }, idempotencyKey: 'batch-1');
  _check(pushRes.isOk, 'sync push succeeded');
  _checkEquals(
    recordingPush.calls.single.variables['idempotencyKey'],
    'batch-1',
    'sync push sent idempotencyKey',
  );
  _check(
    (recordingPush.calls.single.variables['patches']! as Map).containsKey(
      'item-1',
    ),
    'sync push sent entity patch',
  );

  // Empty batch push emits valid payload without throwing.
  final emptyPushRes = await pushTransport.push(
    const <String, ZorphyPatch<CatalogItem>>{},
    idempotencyKey: 'batch-empty',
  );
  _check(emptyPushRes.isOk, 'empty batch push succeeded');

  // Server failure on push surfaces as typed AppFailure.
  final failingPushTransport = GraphqlSyncTransport<CatalogItem, String>(
    port: FakeGraphqlPort(
      failure: const ConflictFailure(message: 'stale version'),
    ),
    context: ZfaContext.root,
    pullOperation: pullOp,
    pushOperation: pushOp,
  );
  final failedPush = await failingPushTransport.push(
    <String, ZorphyPatch<CatalogItem>>{'item-1': diffPatch},
    idempotencyKey: 'batch-fail',
  );
  _check(
    failedPush.errorOrNull is ConflictFailure,
    'push conflict propagated as ConflictFailure',
  );

  _pass(
    'REQ-07',
    'Sync pull/push transport with generated CatalogItem + CatalogItemPatch',
  );
}

// ---------------------------------------------------------------------------
// REQ-08: Testing Harness Fakes & Call Recording
// ---------------------------------------------------------------------------
Future<void> _runReq08() async {
  const delay = Duration(milliseconds: 25);
  final fake = FakeGraphqlPort(
    response: const GraphqlResponseEnvelope<Object?>(data: 'ok-value'),
    delay: delay,
    streamResponses: const <GraphqlResponseEnvelope<Object?>>[
      GraphqlResponseEnvelope<Object?>(data: 1),
      GraphqlResponseEnvelope<Object?>(data: 2),
      GraphqlResponseEnvelope<Object?>(data: 3),
    ],
  );
  final recorder = RecordingGraphqlPort(fake);

  final strOp = GraphqlOperation<Map<String, Object?>, String>(
    document: 'query Echo { echo }',
    operationName: 'Echo',
    decodeData: (data) => BoundaryOk(data['v']! as String),
  );
  final sw = Stopwatch()..start();
  final unaryRes = await recorder.execute(strOp, context: ZfaContext.root());
  sw.stop();
  _checkEquals(
    unaryRes.valueOrNull?.data,
    'ok-value',
    'FakeGraphqlPort response',
  );
  _check(
    sw.elapsedMilliseconds >= 20,
    'FakeGraphqlPort delay measurably waited (${sw.elapsedMilliseconds}ms)',
  );

  final intOp = GraphqlOperation<Map<String, Object?>, int>(
    document: 'subscription Count { count }',
    operationName: 'Count',
    kind: GraphqlOperationKind.subscription,
    decodeData: (data) => BoundaryOk(data['n']! as int),
  );
  final events = await recorder
      .subscribe(
        intOp,
        variables: const <String, Object?>{'from': 1},
        context: ZfaContext.root(),
      )
      .toList();
  _checkEquals(events.map((e) => e.valueOrNull?.data).toList(), <int?>[
    1,
    2,
    3,
  ], 'FakeGraphqlPort streamResponses delivered in order');

  _checkEquals(fake.executedDocuments, <String>[
    'query Echo { echo }',
  ], 'executedDocuments');
  _checkEquals(fake.subscribedDocuments, <String>[
    'subscription Count { count }',
  ], 'subscribedDocuments');
  _checkEquals(recorder.calls.length, 2, 'two recorded GraphqlCall entries');
  final GraphqlCall call0 = recorder.calls[0];
  _checkEquals(call0.operationName, 'Echo', 'call0 operationName');
  _checkEquals(call0.kind, GraphqlOperationKind.query, 'call0 kind');
  _check(!call0.subscribed, 'call0 subscribed=false');
  _check(call0.variables.isEmpty, 'null variables encoded to empty map');

  final GraphqlCall call1 = recorder.calls[1];
  _checkEquals(call1.operationName, 'Count', 'call1 operationName');
  _checkEquals(call1.kind, GraphqlOperationKind.subscription, 'call1 kind');
  _check(call1.subscribed, 'call1 subscribed=true');
  _checkEquals(call1.variables['from'], 1, 'call1 variables recorded');

  // Scripted AppFailure.
  final failingFake = FakeGraphqlPort(
    failure: const RateLimitFailure(message: 'slow down'),
  );
  final failRes = await failingFake.execute(strOp, context: ZfaContext.root());
  _check(
    failRes.errorOrNull is RateLimitFailure,
    'FakeGraphqlPort returns scripted AppFailure',
  );

  _pass('REQ-08', 'FakeGraphqlPort, RecordingGraphqlPort & GraphqlCall');
}
