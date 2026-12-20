import 'dart:async';

import 'package:zuraffa_core/zuraffa_core.dart';

/// Observes [context]'s cancellation token.
///
/// The kernel exposes cancellation as the public
/// [CancellationToken.onCancel] future; it has no public detachable
/// registration (`addCancelListener` is `@internal`), so a listener cannot be
/// withdrawn. On a token that is never cancelled each caller leaves one
/// pending callback behind, bounded by the token's lifetime - and a
/// request-scoped child token releases them with the request.
Future<void> cancellationSignal(ZfaContext context) =>
    context.cancellation.onCancel;
