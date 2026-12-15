import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:zuraffa_core/zuraffa_core.dart';
import 'package:zuraffa_graphql/testing.dart';
import 'package:zuraffa_graphql/zuraffa_graphql.dart';

GraphqlOperation<Map<String, Object?>, String> _operation() {
  return GraphqlOperation<Map<String, Object?>, String>(
    document: 'query Q { name }',
    operationName: 'Q',
    kind: GraphqlOperationKind.subscription,
    encodeVariables: (variables) => variables,
    decodeData: (data) => BoundaryOk(data['name']! as String),
  );
}

void main() {
  group('FakeGraphqlPort', () {
    test('answers the scripted envelope and records the documents', () async {
      final port = FakeGraphqlPort(
        response: const GraphqlResponseEnvelope<Object?>(data: 'ok'),
      );
      final result = await port.execute(
        _operation(),
        variables: <String, Object?>{'a': 1},
        context: ZfaContext.root(),
      );
      expect(result.valueOrNull!.data, 'ok');
      expect(port.executedDocuments, <String>['query Q { name }']);
      expect(port.subscribedDocuments, isEmpty);
    });

    test('answers the scripted failure', () async {
      final port = FakeGraphqlPort(
        failure: const TimeoutFailure(message: 'slow'),
      );
      final result = await port.execute(
        _operation(),
        context: ZfaContext.root(),
      );
      expect(result.errorOrNull, isA<TimeoutFailure>());
    });

    test('delays the answer when asked', () async {
      final port = FakeGraphqlPort(delay: const Duration(milliseconds: 5));
      final result = await port.execute(
        _operation(),
        context: ZfaContext.root(),
      );
      expect(result.valueOrNull, isNotNull);
    });

    test('streams the scripted envelopes', () async {
      final port = FakeGraphqlPort(
        streamResponses: const <GraphqlResponseEnvelope<Object?>>[
          GraphqlResponseEnvelope<Object?>(data: 'a'),
          GraphqlResponseEnvelope<Object?>(data: 'b'),
        ],
      );
      final events = await port
          .subscribe(_operation(), context: ZfaContext.root())
          .toList();
      expect(events.map((event) => event.valueOrNull!.data), <String>[
        'a',
        'b',
      ]);
      expect(port.subscribedDocuments, hasLength(1));
    });

    test('streams the failure then closes', () async {
      final port = FakeGraphqlPort(
        failure: const NetworkFailure(message: 'reset'),
        streamResponses: const <GraphqlResponseEnvelope<Object?>>[
          GraphqlResponseEnvelope<Object?>(data: 'a'),
        ],
      );
      final events = await port
          .subscribe(_operation(), context: ZfaContext.root())
          .toList();
      expect(events.single.errorOrNull, isA<NetworkFailure>());
    });
  });

  group('RecordingGraphqlPort', () {
    test('records unary calls and delegates the answer', () async {
      final port = RecordingGraphqlPort(
        FakeGraphqlPort(
          response: const GraphqlResponseEnvelope<Object?>(data: 'ok'),
        ),
      );
      final result = await port.execute(
        _operation(),
        variables: <String, Object?>{'a': 1},
        context: ZfaContext.root(),
      );
      expect(result.valueOrNull!.data, 'ok');
      final call = port.calls.single;
      expect(call.document, 'query Q { name }');
      expect(call.operationName, 'Q');
      expect(call.kind, GraphqlOperationKind.subscription);
      expect(call.variables, <String, Object?>{'a': 1});
      expect(call.subscribed, isFalse);
    });

    test('records subscription calls', () async {
      final port = RecordingGraphqlPort(FakeGraphqlPort());
      await port.subscribe(_operation(), context: ZfaContext.root()).toList();
      expect(port.calls.single.subscribed, isTrue);
    });
  });
}
