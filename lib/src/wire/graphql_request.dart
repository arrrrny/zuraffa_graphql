import 'package:zorphy_annotation/zorphy_annotation.dart';

import '../operation/graphql_operation.dart';
import 'graphql_upload.dart';

part 'graphql_request.zorphy.dart';

/// One GraphQL request on its way through the interceptor chain.
///
/// It carries the pre-printed document and the wire variables - never an AST -
/// plus everything an interceptor may contribute: extra headers, protocol
/// extensions (persisted queries) and multipart uploads.
///
/// It is a Zorphy value archetype (AGENTS.md rules 7 and 10): equality,
/// `copyWith` and the wire codec are generated from the fields below, never
/// hand-written. Only [document], [operationName], [variables] and
/// [extensions] cross the JSON wire ([GraphqlRequest.toWire]); headers,
/// operation kind, uploads and idempotency are transport metadata the
/// generated codec ignores.
@ZorphyValue()
abstract class $GraphqlRequest {
  /// The pre-printed GraphQL document text, sent under the wire key `query`.
  @ZorphyField<GraphqlRequest, String>(wireName: 'query')
  final String document;

  /// The operation name inside [document], when it carries several.
  ///
  /// `copyWith` uses sentinel semantics on this nullable field: passing
  /// `operationName: null` explicitly clears it, while omitting the argument
  /// keeps it.
  final String? operationName;

  /// The kind of operation this request runs.
  @ZorphyField<GraphqlRequest, GraphqlOperationKind>(ignore: true)
  final GraphqlOperationKind kind;

  /// The wire variables.
  final Map<String, Object?> variables;

  /// Headers contributed by the caller and the interceptors so far.
  @ZorphyField<GraphqlRequest, Map<String, String>>(ignore: true)
  final Map<String, String> headers;

  /// Protocol extensions (e.g. `persistedQuery`) sent with the request.
  final Map<String, Object?> extensions;

  /// Multipart uploads attached to this request.
  @ZorphyField<GraphqlRequest, List<GraphqlUpload>>(ignore: true)
  final List<GraphqlUpload> uploads;

  /// Whether a failed attempt of this request may be replayed.
  @ZorphyField<GraphqlRequest, bool>(ignore: true)
  final bool idempotent;

  // coverage:ignore-start an abstract spec is never instantiated
  const $GraphqlRequest({
    required this.document,
    this.operationName,
    this.kind = GraphqlOperationKind.query,
    this.variables = const <String, Object?>{},
    this.headers = const <String, String>{},
    this.extensions = const <String, Object?>{},
    this.uploads = const <GraphqlUpload>[],
    this.idempotent = true,
  });
  // coverage:ignore-end
}
