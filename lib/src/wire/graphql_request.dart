import '../operation/graphql_operation.dart';
import 'graphql_upload.dart';

/// One GraphQL request on its way through the interceptor chain.
///
/// It carries the pre-printed document and the wire variables - never an AST -
/// plus everything an interceptor may contribute: extra headers, protocol
/// extensions (persisted queries) and multipart uploads.
final class GraphqlRequest {
  const GraphqlRequest({
    required this.document,
    this.operationName,
    this.kind = GraphqlOperationKind.query,
    this.variables = const <String, Object?>{},
    this.headers = const <String, String>{},
    this.extensions = const <String, Object?>{},
    this.uploads = const <GraphqlUpload>[],
    this.idempotent = true,
  });

  /// The pre-printed GraphQL document text.
  final String document;

  /// The operation name inside [document], when it carries several.
  final String? operationName;

  /// The kind of operation this request runs.
  final GraphqlOperationKind kind;

  /// The wire variables.
  final Map<String, Object?> variables;

  /// Headers contributed by the caller and the interceptors so far.
  final Map<String, String> headers;

  /// Protocol extensions (e.g. `persistedQuery`) sent with the request.
  final Map<String, Object?> extensions;

  /// Multipart uploads attached to this request.
  final List<GraphqlUpload> uploads;

  /// Whether a failed attempt of this request may be replayed.
  final bool idempotent;

  /// A copy with the given fields replaced.
  GraphqlRequest copyWith({
    String? document,
    String? operationName,
    GraphqlOperationKind? kind,
    Map<String, Object?>? variables,
    Map<String, String>? headers,
    Map<String, Object?>? extensions,
    List<GraphqlUpload>? uploads,
    bool? idempotent,
  }) {
    return GraphqlRequest(
      document: document ?? this.document,
      operationName: operationName ?? this.operationName,
      kind: kind ?? this.kind,
      variables: variables ?? this.variables,
      headers: headers ?? this.headers,
      extensions: extensions ?? this.extensions,
      uploads: uploads ?? this.uploads,
      idempotent: idempotent ?? this.idempotent,
    );
  }

  /// The GraphQL-over-HTTP payload (`query`, `variables`, `operationName`,
  /// `extensions`).
  Map<String, Object?> toJson() => <String, Object?>{
    'query': document,
    if (operationName != null) 'operationName': operationName,
    if (variables.isNotEmpty) 'variables': variables,
    if (extensions.isNotEmpty) 'extensions': extensions,
  };
}
