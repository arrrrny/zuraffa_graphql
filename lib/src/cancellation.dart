import 'dart:async';

import 'package:zuraffa_core/zuraffa_core.dart';

/// A request-scoped view of [ZfaContext.cancellation].
///
/// The kernel exposes cancellation as the public
/// [CancellationToken.onCancel] future: it can be awaited any number of
/// times, but a callback attached to it can never be withdrawn
/// (`addCancelListener` is `@internal`). Attaching those callbacks to a
/// long-lived root token would let them accumulate with every request.
///
/// This scope attaches to a child token instead. [dispose] cancels the child,
/// which detaches it from its parent, so the parent never retains the
/// request's callback once the request is over.
///
/// [signal] completes only when the CONTEXT's token is cancelled - not when
/// [dispose] cancels the child - so a caller that reads
/// [ZfaContext.abortFailure] after it fires always finds one.
final class CancellationScope {
  CancellationScope(ZfaContext context) : _context = context {
    _child = context.cancellation.newChild();
    unawaited(
      _child.onCancel.then((_) {
        if (_context.cancellation.isCancelled && !_signal.isCompleted) {
          _signal.complete();
        }
      }),
    );
  }

  final ZfaContext _context;
  late final CancellationToken _child;
  final Completer<void> _signal = Completer<void>();

  /// Completes when the context's token is cancelled.
  Future<void> get signal => _signal.future;

  /// Releases this request's child token. Idempotent.
  void dispose() {
    if (!_child.isCancelled) _child.cancel();
  }
}
