import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The CAMC breakdown a tapped notification wants opened. Held in memory until
/// a qualifying (contract staff) session is active. Deliberately independent
/// of auth so auth code may clear it without a provider cycle.
class PendingPushTarget extends Notifier<int?> {
  @override
  int? build() => null;

  void set(int callId) => state = callId;

  void clear() => state = null;
}

final pendingPushTargetProvider =
    NotifierProvider<PendingPushTarget, int?>(PendingPushTarget.new);
