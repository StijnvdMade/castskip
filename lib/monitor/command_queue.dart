import 'dart:async';
import 'dart:collection';

/// One per binding. Run validation inside the job so an operation waiting
/// behind getNowPlaying cannot address a previous video or skip offer.
class CommandQueue {
  final _jobs =
      Queue<({Future<bool> Function() run, Completer<bool> result})>();
  bool _running = false;
  bool get busy => _running;

  Future<bool> submit(Future<bool> Function() run) {
    final result = Completer<bool>();
    _jobs.add((run: run, result: result));
    if (!_running) unawaited(_drain());
    return result.future;
  }

  Future<void> _drain() async {
    _running = true;
    try {
      while (_jobs.isNotEmpty) {
        final job = _jobs.removeFirst();
        try {
          job.result.complete(await job.run());
        } catch (error, stack) {
          job.result.completeError(error, stack);
        }
      }
    } finally {
      _running = false;
    }
  }

  void cancelPending() {
    while (_jobs.isNotEmpty) {
      _jobs.removeFirst().result.complete(false);
    }
  }
}
