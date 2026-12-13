import 'package:code_builder/code_builder.dart' as cb;
import 'package:dart_style/dart_style.dart';

/// Generates the explicit composition wiring for the GraphQL stack.
///
/// v8 has no service locator in a capability package: the generated
/// `configureGraphqlDi` constructs every datasource and repository by hand and
/// hands them to a [GraphqlModule], which owns their lifecycle.
///
/// ```dart
/// final gen = DiGenerator();
/// final code = gen.generate([
///   DiRegistration(name: 'Product', scope: DiScope.singleton),
/// ]);
/// ```
class DiGenerator {
  static final _formatter = DartFormatter(
    languageVersion: DartFormatter.latestLanguageVersion,
  );

  String generate(List<DiRegistration> registrations) {
    final library = cb.Library((b) {
      b.directives.add(
        cb.Directive.import('package:zuraffa_graphql/zuraffa_graphql.dart'),
      );
      b.directives.add(
        cb.Directive.import('package:graphql_plus/graphql_plus.dart'),
      );

      // Add relative imports for each datasource and repository
      for (final reg in registrations) {
        final snakeName = _snakeCase(reg.name);
        b.directives.add(
          cb.Directive.import('datasources/${snakeName}_datasource.dart'),
        );
        b.directives.add(
          cb.Directive.import('repositories/${snakeName}_repository.dart'),
        );
      }

      b.body.add(
        cb.Method((m) {
          m
            ..name = 'configureGraphqlDi'
            ..returns = cb.refer('GraphqlModule')
            ..requiredParameters.add(
              cb.Parameter((p) {
                p
                  ..name = 'client'
                  ..type = cb.refer('GraphQLClient');
              }),
            )
            ..body = cb.Block((bl) {
              final services = <String>[];
              for (final reg in registrations) {
                final datasourceType = '\$${reg.name}Datasource';
                final repoInterface = '${reg.name}Repository';
                final repoImpl = '${reg.name}RepositoryImpl';
                final datasourceVar = '${_lowerCamel(reg.name)}Datasource';
                final repositoryVar = '${_lowerCamel(reg.name)}Repository';

                // Explicit constructor injection: the datasource receives the
                // client, the repository receives the datasource. No container.
                bl.statements.add(
                  cb.Code('final $datasourceVar = $datasourceType(client);'),
                );
                bl.statements.add(
                  cb.Code('final $repositoryVar = $repoImpl($datasourceVar);'),
                );
                services
                  ..add(datasourceVar)
                  ..add(repositoryVar);

                // Keep the interface name in the emitted comment so the
                // wiring stays traceable to the registration it replaces.
                bl.statements.add(cb.Code('// $repoInterface'));
              }
              bl.statements.add(
                cb.Code(
                  'return GraphqlModule(client: client, services: [${services.join(', ')}]);',
                ),
              );
            });
        }),
      );
    });

    final emitter = cb.DartEmitter();
    final raw = library.accept(emitter).toString();
    var formatted = raw;
    try {
      formatted = _formatter.format(raw);
    } on FormatterException {
      // Fallback: unformatted code is better than a crash.
    }
    return formatted;
  }

  String _lowerCamel(String name) =>
      name.isEmpty ? name : name[0].toLowerCase() + name.substring(1);

  String _snakeCase(String name) {
    // Handle acronyms and consecutive uppercase letters properly:
    // ProductID -> product_id, SKU -> sku, HTTPRequest -> http_request
    return name
        .replaceAllMapped(
          // Insert underscore before uppercase that follows lowercase or digit,
          // or before the last uppercase in a sequence (e.g., HTTPRequest -> HTTP_Request)
          RegExp(r'([a-z0-9])([A-Z])|([A-Z])([A-Z][a-z])'),
          (m) => m.group(1) != null
              ? '${m.group(1)}_${m.group(2)}'
              : '${m.group(3)}_${m.group(4)}',
        )
        .toLowerCase();
  }
}

/// A single DI registration for a generated datasource + repository pair.
class DiRegistration {
  DiRegistration({required this.name, this.scope = DiScope.singleton});
  final String name;
  final DiScope scope;
}

/// Lifecycle scope for a generated registration.
///
/// With explicit constructor injection the scope is the caller's concern; the
/// generated wiring constructs one instance per `configureGraphqlDi` call.
enum DiScope { singleton, transient }
