import 'package:zorphy_annotation/zorphy_annotation.dart';

/// The three GraphQL operation kinds.
///
/// The kind decides how the operation travels: [query] and [mutation] are
/// unary calls, [subscription] is a long-lived stream, and only [query] is
/// idempotent by default (see [GraphqlOperation.isIdempotent]).
enum GraphqlOperationKind { query, mutation, subscription }

/// A compile-time pre-printed GraphQL operation.
///
/// The `document` is a constant string produced by code generation or written
/// by hand once - it is never parsed into an AST at runtime, so no `gql()`
/// call and no GraphQL parser sits on the call path.
///
/// Decoding is a trust boundary: [decodeData] receives the untyped
/// `Map<String, Object?>` the server sent and answers a
/// [ZorphyBoundaryResult], so malformed wire data becomes a structured
/// failure instead of a thrown [TypeError].
///
/// ```dart
/// const productById = GraphqlOperation<Map<String, Object?>, Product>(
///   document: 'query Product(\$id: ID!) { product(id: \$id) { id name } }',
///   operationName: 'Product',
///   decodeData: Product.fromJsonBoundary,
/// );
/// ```
final class GraphqlOperation<TVariables, TData> {
  const GraphqlOperation({
    required this.document,
    required this.decodeData,
    this.operationName,
    this.kind = GraphqlOperationKind.query,
    this.encodeVariables,
    this.retryable,
  });

  /// The pre-printed GraphQL document text.
  final String document;

  /// The operation name inside [document], when the document carries several.
  final String? operationName;

  /// What kind of operation this is.
  final GraphqlOperationKind kind;

  /// Encodes typed variables into the GraphQL variables map.
  ///
  /// Optional when `TVariables` is already a `Map<String, Object?>`; required
  /// for every other variable type.
  final Map<String, Object?> Function(TVariables variables)? encodeVariables;

  /// Decodes the response `data` payload at the trust boundary.
  final ZorphyBoundaryResult<TData> Function(Map<String, Object?> data)
  decodeData;

  /// Whether a failed attempt may be retried, overriding the kind's default.
  ///
  /// A mutation is not idempotent by default; an operation that is safe to
  /// replay (an upsert keyed by an idempotency key, say) opts in here.
  final bool? retryable;

  /// Whether a retry may replay this operation.
  ///
  /// [retryable] wins when set; otherwise only [GraphqlOperationKind.query] is
  /// idempotent.
  bool get isIdempotent => retryable ?? kind == GraphqlOperationKind.query;

  /// The wire variables for [variables].
  ///
  /// `null` encodes to the empty map. A non-null value goes through
  /// [encodeVariables] when supplied; a `Map<String, Object?>` is used as-is;
  /// any other type is a programming error and throws [ArgumentError].
  Map<String, Object?> encode(TVariables? variables) {
    if (variables == null) return const <String, Object?>{};
    final encoder = encodeVariables;
    if (encoder != null) return encoder(variables);
    final value = variables;
    if (value is Map<String, Object?>) return value;
    throw ArgumentError.value(
      value,
      'variables',
      'GraphqlOperation needs encodeVariables for a non-map variable type',
    );
  }
}
