import 'package:test/test.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

void main() {
  test('GraphqlModule is a ZfaModule', () {
    expect(GraphqlModule(), isA<ZfaModule>());
  });

  test('the two sync phases accept the kernel types', () {
    final module = GraphqlModule();
    module.registerDescriptors(ZfaTypeRegistry());
    module.configure(ZfaBootstrapBuilder());
  });
}
