import 'dart:async';

import 'package:zuraffa_core/zuraffa_core.dart';

/// A detachable cancellation signal for one in-flight operation.
typedef CancellationSignal = ({Future<void> cancelled, void Function() detach});

/// Observes [context]'s cancellation token with a registration that can be
/// detached.
///
/// The token documents `addCancelListener` for exactly this shape - a caller
/// attaches for its own lifetime and detaches when it settles - so a
/// long-lived token never accumulates listeners from short-lived requests.
/// `onCancel` cannot be used instead: its completer has no removal, so every
/// settled request would leak one on the token.
CancellationSignal cancellationSignal(ZfaContext context) {
  final completer = Completer<void>();
  // ignore: invalid_use_of_internal_member
  final detach = context.cancellation.addCancelListener(() {
    if (!completer.isCompleted) completer.complete();
  });
  return (cancelled: completer.future, detach: detach);
}
