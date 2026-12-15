// api_snapshot.dart - prints (or checks) the public API surface of this package.
//
// The surface is every declaration reachable from the two public entry points,
// `lib/zuraffa_graphql.dart` and `lib/testing.dart`, following relative
// `export` directives. Only signatures are printed - no doc comments and no
// bodies - so the snapshot is stable under implementation changes and diffs
// exactly when the public API moves.
//
// Usage:
//   dart run scripts/api_snapshot.dart          # print the snapshot
//   dart run scripts/api_snapshot.dart --check  # compare with api.txt
//
// Exit codes: 0 = snapshot printed / matches, 1 = api.txt is stale,
// 2 = usage error.
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

const List<String> _entryPoints = <String>[
  'lib/zuraffa_graphql.dart',
  'lib/testing.dart',
];

const String _apiFile = 'api.txt';

void main(List<String> arguments) {
  final check = arguments.contains('--check');
  for (final argument in arguments) {
    if (argument != '--check') {
      stderr.writeln('api_snapshot: unknown argument: $argument');
      exit(2);
    }
  }

  final snapshot = _Snapshot();
  for (final entryPoint in _entryPoints) {
    snapshot.addLibrary(entryPoint);
  }
  final rendered = snapshot.render();

  if (!check) {
    stdout.write(rendered);
    return;
  }

  final file = File(_apiFile);
  final current = file.existsSync() ? file.readAsStringSync() : '';
  if (current == rendered) {
    stdout.writeln('api.txt is up to date');
    return;
  }
  stderr.writeln(
    'api.txt is stale - run `dart run scripts/api_snapshot.dart > api.txt`',
  );
  exit(1);
}

final class _Snapshot {
  final Set<String> _seen = <String>{};
  final List<String> _libraries = <String>[];

  void addLibrary(String path) {
    if (!_seen.add(path)) return;
    final source = File(path).readAsStringSync();
    final unit = parseString(content: source, path: path).unit;

    final entries = <String>[];
    for (final directive in unit.directives.whereType<ExportDirective>()) {
      final uri = directive.uri.stringValue;
      if (uri == null || !uri.startsWith('src/')) continue;
      final exported = _resolve(path, uri);
      if (exported != null) entries.add(exported);
    }

    _libraries.add('${'=' * 78}\n# $path\n${'=' * 78}');
    for (final declaration in unit.declarations) {
      _libraries.add(_declaration(declaration));
    }
    for (final entry in entries) {
      _libraries.add('');
      addLibrary(entry);
    }
  }

  String? _resolve(String from, String uri) {
    final base = from.substring(0, from.lastIndexOf('/'));
    final parts = <String>[...base.split('/'), ...uri.split('/')];
    final resolved = <String>[];
    for (final part in parts) {
      if (part == '.' || part.isEmpty) continue;
      if (part == '..') {
        if (resolved.isNotEmpty) resolved.removeLast();
      } else {
        resolved.add(part);
      }
    }
    final path = resolved.join('/');
    return File(path).existsSync() ? path : null;
  }

  String _declaration(CompilationUnitMember declaration) {
    if (declaration is ClassDeclaration) {
      final modifiers = <String>[
        if (declaration.abstractKeyword != null) 'abstract',
        if (declaration.baseKeyword != null) 'base',
        if (declaration.interfaceKeyword != null) 'interface',
        if (declaration.finalKeyword != null) 'final',
        if (declaration.sealedKeyword != null) 'sealed',
        if (declaration.mixinKeyword != null) 'mixin',
      ];
      final namePart = declaration.namePart;
      final header =
          '${modifiers.isEmpty ? '' : '${modifiers.join(' ')} '}'
          'class ${namePart.typeName.lexeme}'
          '${_typeParameters(namePart.typeParameters)}';
      return _withMembers(header, declaration.body.members);
    }
    if (declaration is EnumDeclaration) {
      final values = declaration.body.constants
          .map((constant) => constant.name.lexeme)
          .join(', ');
      final header = 'enum ${declaration.namePart.typeName.lexeme} { $values }';
      return _withMembers(header, declaration.body.members);
    }
    if (declaration is MixinDeclaration) {
      final header =
          'mixin ${declaration.name.lexeme}'
          '${_typeParameters(declaration.typeParameters)}';
      return _withMembers(header, declaration.body.members);
    }
    if (declaration is ExtensionDeclaration) {
      final name = declaration.name?.lexeme ?? '';
      final on = declaration.onClause?.extendedType.toSource() ?? '';
      return _withMembers('extension $name on $on', declaration.body.members);
    }
    if (declaration is FunctionDeclaration) {
      final expression = declaration.functionExpression;
      final returnType = declaration.returnType?.toSource();
      final typeParameters = _typeParameters(expression.typeParameters);
      final parameters = expression.parameters?.toSource() ?? '()';
      return '${returnType ?? 'dynamic'} ${declaration.name.lexeme}'
          '$typeParameters$parameters;';
    }
    if (declaration is TopLevelVariableDeclaration) {
      return '${declaration.variables.toSource()};';
    }
    if (declaration is GenericTypeAlias) {
      final name = declaration.toSource().split('=').first.trim();
      return '$name = ${declaration.type.toSource()};';
    }
    return declaration.toSource().split('\n').first;
  }

  String _withMembers(String header, Iterable<ClassMember> members) {
    final lines = <String>[header];
    for (final member in members) {
      final line = _member(member);
      if (line != null) lines.add('  $line');
    }
    return lines.join('\n');
  }

  String? _member(ClassMember member) {
    if (member is MethodDeclaration) {
      final name = member.name.lexeme;
      if (name.startsWith('_')) return null;
      final returnType = member.returnType?.toSource();
      final parameters = member.parameters?.toSource() ?? '()';
      final typeParameters = _typeParameters(member.typeParameters);
      if (member.isGetter) return '${returnType ?? 'dynamic'} get $name;';
      if (member.isSetter) {
        final parameter = member.parameters?.parameters.single.toSource();
        return 'set $name($parameter);';
      }
      return '${returnType ?? 'dynamic'} $name$typeParameters$parameters;';
    }
    if (member is ConstructorDeclaration) {
      final name = member.name?.lexeme;
      if (name != null && name.startsWith('_')) return null;
      final factory = member.factoryKeyword != null ? 'factory ' : '';
      final typeName = member.typeName?.name ?? '';
      final suffix = name == null ? '' : '.$name';
      return '$factory$typeName$suffix${member.parameters.toSource()};';
    }
    if (member is FieldDeclaration) {
      final fields = member.fields;
      final names = fields.variables
          .map((variable) => variable.name.lexeme)
          .where((name) => !name.startsWith('_'))
          .toList();
      if (names.isEmpty) return null;
      return '${fields.type?.toSource() ?? 'dynamic'} ${names.join(', ')};';
    }
    return null;
  }

  String _typeParameters(TypeParameterList? parameters) =>
      parameters?.toSource() ?? '';

  String render() => '${_libraries.join('\n')}\n';
}
