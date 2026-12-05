import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gssms_mobile/features/camc_breakdowns/data/camc_breakdown_repository.dart';
import 'package:gssms_mobile/features/camc_breakdowns/domain/models/camc_breakdown.dart';

/// The signed-in contract staff member's open CAMC breakdowns. In-memory
/// only; invalidated on sign-out (see `clearOperationalSession`).
final camcBreakdownListProvider =
    AsyncNotifierProvider<CamcBreakdownListController, List<CamcBreakdown>>(
        CamcBreakdownListController.new);

class CamcBreakdownListController extends AsyncNotifier<List<CamcBreakdown>> {
  @override
  Future<List<CamcBreakdown>> build() {
    return ref.read(camcBreakdownRepositoryProvider).list();
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(
        () => ref.read(camcBreakdownRepositoryProvider).list());
  }

  /// Acknowledges [id] and swaps the updated row into the list. Returns the
  /// updated breakdown; throws [CamcBreakdownException] on failure.
  Future<CamcBreakdown> acknowledge(int id) async {
    final updated =
        await ref.read(camcBreakdownRepositoryProvider).acknowledge(id);
    _replace(updated);
    return updated;
  }

  void _replace(CamcBreakdown updated) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData([
      for (final c in current) c.id == updated.id ? updated : c,
    ]);
  }

  void remove(int id) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData([
      for (final c in current)
        if (c.id != id) c
    ]);
  }
}

/// Number of unacknowledged breakdowns, or null while loading / on error.
final camcUnacknowledgedCountProvider = Provider<int?>((ref) {
  final list = ref.watch(camcBreakdownListProvider);
  return list.whenOrNull(
    data: (items) => items.where((c) => !c.acknowledged).length,
  );
});
