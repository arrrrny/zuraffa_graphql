/// The GraphQL schema/codegen surface owned by this package.
///
/// v8 removed the GraphQL stack from the Zuraffa kernel, so the capability
/// package owns the schema model, the SDL/introspection readers and the
/// code generators that were previously reached through `package:zuraffa`.
library;

export 'cache/schema_cache.dart';
export 'document/document_builder.dart';
export 'codegen/codegen_types.dart';
export 'codegen/dto_generator.dart';
export 'codegen/entity_generator.dart';
export 'codegen/error_mapping_config.dart';
export 'codegen/union_generator.dart';
export 'codegen/union_result_handler.dart';
export 'graphql_schema.dart';
export 'mapping/dart_type_namer.dart';
export 'mapping/type_mapper.dart';
export 'schema/schema_parser.dart';
export 'types/graphql_type.dart';
