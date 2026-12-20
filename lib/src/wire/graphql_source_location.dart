import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'graphql_source_location.zorphy.dart';

/// A line/column location inside a GraphQL document.
///
/// It crosses the wire inside [GraphqlError.locations], so it is a Zorphy
/// value archetype: equality, `copyWith` and the wire codec are generated
/// from the fields below, never hand-written (AGENTS.md rules 7 and 10).
@ZorphyValue()
abstract class $GraphqlSourceLocation {
  /// One-based line number.
  final int line;

  /// One-based column number.
  final int column;

  // coverage:ignore-start an abstract spec is never instantiated
  const $GraphqlSourceLocation({required this.line, required this.column});
  // coverage:ignore-end
}
