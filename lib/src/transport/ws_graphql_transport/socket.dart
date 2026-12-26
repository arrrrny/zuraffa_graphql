part of '../ws_graphql_transport.dart';

/// The minimal socket a GraphQL WebSocket transport needs.
///
/// The transport drives this port instead of a concrete `WebSocketChannel`, so
/// a proof supplies a plain in-memory socket and the platform package stays in
/// the adapter below.
abstract interface class GraphqlWebSocket {
  /// Completes when the connection is established.
  Future<void> get ready;

  /// Messages arriving from the server.
  Stream<Object?> get messages;

  /// Sends one message.
  void send(Object? message);

  /// Closes the connection.
  Future<void> close();
}

/// [GraphqlWebSocket] over `package:web_socket_channel`.
final class WebSocketChannelGraphqlSocket implements GraphqlWebSocket {
  const WebSocketChannelGraphqlSocket(this._channel);

  final WebSocketChannel _channel;

  @override
  Future<void> get ready => _channel.ready;

  @override
  Stream<Object?> get messages => _channel.stream;

  @override
  void send(Object? message) => _channel.sink.add(message);

  @override
  Future<void> close() => _channel.sink.close();
}

/// Opens a [GraphqlWebSocket] to [endpoint].
///
/// The seam exists so tests (and hosts with their own socket stack) can supply
/// the socket. The default connects with the `graphql-transport-ws`
/// subprotocol.
typedef GraphqlWebSocketConnector = GraphqlWebSocket Function(Uri endpoint);

GraphqlWebSocket _defaultConnector(Uri endpoint) =>
    WebSocketChannelGraphqlSocket(
      WebSocketChannel.connect(
        endpoint,
        protocols: const <String>['graphql-transport-ws'],
      ),
    );
