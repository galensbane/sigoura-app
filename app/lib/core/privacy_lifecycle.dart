import 'package:flutter/foundation.dart';

/// Tracks the monotonic in-memory [sessionEpoch] invalidation counter used to
/// discard stale asynchronous callbacks after explicit user reset actions
/// (`Cancel`, `Clear`, `New Check`, or `Disclaimer Decline / Back`).
class PrivacySessionController extends ChangeNotifier {
  int _sessionEpoch = 0;

  int get sessionEpoch => _sessionEpoch;

  /// Increments [sessionEpoch] and notifies listeners to cancel any in-flight
  /// analysis and clear active result/input state on explicit user reset.
  int invalidateSession() {
    _sessionEpoch += 1;
    notifyListeners();
    return _sessionEpoch;
  }
}
