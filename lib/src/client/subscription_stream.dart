import 'dart:async';

import 'package:graphql_plus/graphql_plus.dart';
import 'package:zuraffa_core/zuraffa_core.dart';

/// Converts a GraphQL subscription [Stream] into a stream of [Result] values.
///
/// ```dart
/// final stream = SubscriptionStream<Product>(
///   client: client,
///   document: subscriptionDocument,
///   parser: (data) => $Product.fromJson(data['productUpdated']),
/// );
///
/// stream.toResultStream().listen((result) {
///   switch (result) {
///     case Ok(value: final product):
///       // ...
///     case Err(failure: final failure):
///       // ...
///   }
/// });
/// ```
class SubscriptionStream<T> {
  SubscriptionStream({
    required this.client,
    required this.document,
    required this.parser,
    this.variables = const {},
  });

  final GraphQLClient client;
  final String document;
  final T Function(Map<String, dynamic> data) parser;
  final Map<String, dynamic> variables;

  /// The raw GraphQL subscription stream.
  Stream<QueryResult> get rawStream {
    return client.subscribe(
      SubscriptionOptions(document: gql(document), variables: variables),
    );
  }

  /// A parsed stream of [Result] values.
  Stream<Result<T, AppFailure>> toResultStream() {
    return rawStream.map((result) {
      if (result.hasException) {
        return Err<T, AppFailure>(
          NetworkFailure(message: result.exception.toString()),
        );
      }
      final data = result.data;
      if (data == null) {
        return Err<T, AppFailure>(
          const UnexpectedFailure(message: 'No data in subscription'),
        );
      }
      try {
        return Ok<T, AppFailure>(parser(data));
      } catch (e) {
        return Err<T, AppFailure>(
          UnexpectedFailure(message: 'Parse error: $e'),
        );
      }
    });
  }

  /// A [Result] stream that updates on each subscription event.
  ///
  /// The returned stream is resilient to transient errors: if the subscription
  /// stream emits an error or completes, it is recreated, preserving the
  /// stream for long-lived watchXxx() usage.
  Stream<Result<T, AppFailure>> toResilientResultStream() {
    return _createResilientStream();
  }

  /// Create a stream that automatically retries subscription on errors.
  Stream<Result<T, AppFailure>> _createResilientStream() {
    late StreamController<Result<T, AppFailure>> controller;
    StreamSubscription<Result<T, AppFailure>>? subscription;

    void subscribe() {
      subscription?.cancel();
      subscription = toResultStream().listen(
        (result) {
          if (!controller.isClosed) {
            controller.add(result);
          }
        },
        onError: (Object e, StackTrace st) {
          // Emit the error as a failure result, then retry the subscription.
          if (!controller.isClosed) {
            controller.add(Err<T, AppFailure>(AppFailure.from(e, st)));
            // Recreate the subscription after a brief delay to avoid tight loops.
            Future.delayed(const Duration(milliseconds: 100), () {
              if (!controller.isClosed) {
                subscribe();
              }
            });
          }
        },
        onDone: () {
          // If the stream completes without error, recreate it to maintain
          // the long-lived subscription behavior. A client that completes
          // subscriptions sooner (graphql_plus settles/cancels on completion)
          // would otherwise turn this into a tight reconnect loop, so back
          // off by the same delay the error path uses.
          if (!controller.isClosed) {
            Future.delayed(const Duration(milliseconds: 100), () {
              if (!controller.isClosed) {
                subscribe();
              }
            });
          }
        },
      );
    }

    controller = StreamController<Result<T, AppFailure>>(
      onListen: subscribe,
      onCancel: () {
        subscription?.cancel();
        subscription = null;
      },
    );

    return controller.stream;
  }
}

/// Extension for easy subscription-to-[Result] conversion.
extension GraphQLClientSubscription on GraphQLClient {
  /// Subscribe to a document and return a [Result] stream.
  Stream<Result<T, AppFailure>> subscribeTo<T>({
    required String document,
    required T Function(Map<String, dynamic> data) parser,
    Map<String, dynamic> variables = const {},
  }) {
    return SubscriptionStream<T>(
      client: this,
      document: document,
      parser: parser,
      variables: variables,
    ).toResilientResultStream();
  }
}
