/// GraphQL protocol driver for Zuraffa (the Layer 1.5 runtime).

///
/// This package is a small, hand-written protocol driver over the
/// `zuraffa_core` kernel: typed operations, HTTP and WebSocket transports, an
/// interceptor chain and a sync transport. Schema introspection, SDL parsing
/// and code generation live exclusively in `zuraffa_codegen`.
library;

export 'src/failure/graphql_failure_mapper.dart';
export 'src/interceptor/graphql_interceptors.dart';
export 'src/module/graphql_module.dart';
export 'src/operation/graphql_operation.dart';
export 'src/port/graphql_client.dart';
export 'src/port/graphql_port.dart';
export 'src/sync/graphql_sync_transport.dart';
export 'src/transport/graphql_transport.dart';
export 'src/transport/http_graphql_transport.dart';
export 'src/transport/persisted_query.dart';
export 'src/transport/ws_graphql_transport.dart';
export 'src/wire/graphql_error.dart';
export 'src/wire/graphql_request.dart';
export 'src/wire/graphql_response.dart';
export 'src/wire/graphql_source_location.dart';
export 'src/wire/graphql_upload.dart';
