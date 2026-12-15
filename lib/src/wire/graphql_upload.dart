/// One file part of a GraphQL multipart upload.
///
/// The [path] is the JSON path inside the request `variables` the file
/// replaces, in the GraphQL multipart request convention: `variables.file`
/// for a top-level variable, `variables.input.avatar` for a nested one. The
/// variable at that path must be `null` in the request payload.
final class GraphqlUpload {
  const GraphqlUpload({
    required this.path,
    required this.bytes,
    this.filename = 'file',
  });

  /// The JSON path of the variable this file fills, e.g. `variables.file`.
  final String path;

  /// The file contents.
  final List<int> bytes;

  /// The filename the server sees.
  final String filename;
}
