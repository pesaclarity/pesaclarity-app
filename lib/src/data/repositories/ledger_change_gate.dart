import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Holds back notices that the ledger changed while a long run of writes,
/// such as reading a large inbox, is under way, and gives one notice when it
/// ends. Screens that recompute from the whole ledger on each notice then
/// recompute once for the run, not once per batch of messages, and keep
/// what they showed meanwhile; the writes themselves are not held.
class LedgerChangeGate {
  int _holds = 0;
  final _released = StreamController<void>.broadcast(sync: true);

  /// Whether a run is under way.
  bool get held => _holds > 0;

  /// Each time the last run under way ends.
  Stream<void> get released => _released.stream;

  /// Runs [run] with notices held, giving them once it ends, however it
  /// ends.
  Future<T> during<T>(Future<T> Function() run) async {
    _holds++;
    try {
      return await run();
    } finally {
      _holds--;
      if (_holds == 0) _released.add(null);
    }
  }

  void dispose() => _released.close();

  /// [changes] while no run is under way; during one, a single notice when
  /// it ends, if anything changed meanwhile.
  Stream<void> gate(Stream<void> changes) {
    late final StreamController<void> out;
    StreamSubscription<void>? source;
    StreamSubscription<void>? ends;
    var pending = false;
    out = StreamController<void>(
      onListen: () {
        source = changes.listen(
          (_) {
            if (held) {
              pending = true;
            } else {
              out.add(null);
            }
          },
          onError: out.addError,
          onDone: out.close,
        );
        ends = released.listen((_) {
          if (pending) {
            pending = false;
            out.add(null);
          }
        });
      },
      onCancel: () async {
        await ends?.cancel();
        await source?.cancel();
      },
    );
    return out.stream;
  }
}

/// The app's one [LedgerChangeGate].
final ledgerChangeGateProvider = Provider<LedgerChangeGate>((ref) {
  final gate = LedgerChangeGate();
  ref.onDispose(gate.dispose);
  return gate;
});
