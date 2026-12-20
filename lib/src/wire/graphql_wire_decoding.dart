import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'graphql_error.dart';

/// Decodes one inbound error entry, never dropping it.
///
/// The payload arrives from the network: a non-map entry, or one whose
/// declared fields are mistyped, used to be discarded silently - and could
/// even fail the whole response, because the generated codec folds a nested
/// violation into its parent. A rejected entry becomes a placeholder naming
/// the bad value instead: an error the server sent must not vanish, and the
/// rest of the response must still decode.
GraphqlError decodeErrorEntry(Object? entry) {
  if (entry is Map) {
    final wire = <String, Object?>{
      for (final field in entry.entries) field.key.toString(): field.value,
    };
    final result = GraphqlError.fromWire(wire);
    if (result case BoundaryOk<GraphqlError>(:final value)) return value;
  }
  return GraphqlError(message: 'Malformed GraphQL error: $entry');
}

/// [wire] with every error entry normalized to one the codec can decode.
///
/// Paired with a tolerant response decode, one malformed error entry no
/// longer fails the whole response and no longer loses its siblings.
Map<String, Object?> normalizeInboundResponse(Map<String, Object?> wire) {
  final errors = wire['errors'];
  if (errors is! List) return wire;
  return <String, Object?>{
    ...wire,
    'errors': <Object?>[
      for (final entry in errors) decodeErrorEntry(entry).toWire(),
    ],
  };
}
