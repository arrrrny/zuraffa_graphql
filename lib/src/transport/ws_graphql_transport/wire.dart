part of '../ws_graphql_transport.dart';

Result<GraphqlWireResponse, AppFailure> _wireOf(Object? payload) {
  if (payload is! Map) {
    return Err(
      AppFailure.network(
        message:
            'A GraphQL response must be a JSON object, '
            'got ${payload.runtimeType}',
        reason: NetworkFailureReason.protocol,
      ),
    );
  }
  final wire = <String, Object?>{
    for (final entry in payload.entries) entry.key.toString(): entry.value,
  };
  try {
    return Ok(
      GraphqlWireResponse.fromWire(
        // Tolerant for the same reason as the HTTP transport: a server may
        // add keys this driver does not model, and a malformed error entry
        // must not fail the whole message.
        normalizeInboundResponse(wire),
        mode: ZorphyWireMode.tolerant,
      ).getOrThrow(),
    );
  } on StateError catch (error) {
    return Err(
      AppFailure.network(
        message: error.message,
        reason: NetworkFailureReason.protocol,
      ),
    );
  }
}

List<GraphqlError> _errorsOf(Object? payload) {
  final Object? entries;
  if (payload is List) {
    entries = payload;
  } else if (payload is Map) {
    entries = payload['errors'];
  } else {
    entries = null;
  }
  if (entries is! List) return const <GraphqlError>[];
  return <GraphqlError>[for (final entry in entries) decodeErrorEntry(entry)];
}
