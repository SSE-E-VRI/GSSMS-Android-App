import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/auth/session_cleanup.dart';
import 'package:gssms_mobile/core/database/local_cache_service.dart';
import 'package:gssms_mobile/core/services/profile_photo_cache.dart';
import 'package:gssms_mobile/core/sync/sync_manager.dart';
import 'package:gssms_mobile/features/deficiencies/data/deficiency_repository.dart';
import 'package:gssms_mobile/features/deficiencies/presentation/controllers/deficiency_controllers.dart';
import 'package:mocktail/mocktail.dart';

class _MockDefRepo extends Mock implements IDeficiencyRepository {}

final _cleanup = Provider.family<Future<bool>, bool>(
    (ref, preserve) => clearOperationalSession(ref,
        preserveOfflineQueue: preserve));

void main() {
  late Directory dir;
  late ProviderContainer container;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cleanup_test_');
    final repo = _MockDefRepo();
    when(() => repo.fetchPendingDeficiencies()).thenAnswer((_) async => []);
    container = ProviderContainer(overrides: [
      localCacheServiceProvider.overrideWithValue(InMemoryLocalCacheService()),
      profilePhotoCacheProvider.overrideWithValue(
          ProfilePhotoCache(baseUrl: 'http://x', storageDir: dir)),
      deficiencyRepositoryProvider.overrideWithValue(repo),
    ]);
  });
  tearDown(() {
    container.dispose();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('logout wipe clears the profile photo disk cache (MOB-12)', () async {
    File('${dir.path}/profile_1_local.jpg').writeAsBytesSync([1, 2, 3]);
    await container.read(_cleanup(false));
    expect(dir.listSync(), isEmpty);
  });

  test('session-expiry cleanup keeps photos (same user returns)', () async {
    File('${dir.path}/profile_1_local.jpg').writeAsBytesSync([1, 2, 3]);
    await container.read(_cleanup(true));
    expect(dir.listSync(), hasLength(1));
  });

  test('deficiency needs-action count is invalidated on cleanup (MOB-11)',
      () async {
    var calls = 0;
    final repo = _MockDefRepo();
    when(() => repo.fetchPendingDeficiencies()).thenAnswer((_) async {
      calls++;
      return [];
    });
    final c = ProviderContainer(overrides: [
      localCacheServiceProvider.overrideWithValue(InMemoryLocalCacheService()),
      profilePhotoCacheProvider.overrideWithValue(
          ProfilePhotoCache(baseUrl: 'http://x', storageDir: dir)),
      deficiencyRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(c.dispose);
    final sub = c.listen(deficiencyNeedsActionCountProvider, (_, __) {});
    await c.read(deficiencyNeedsActionCountProvider.future);
    expect(calls, 1);
    await c.read(_cleanup(false));
    await c.read(deficiencyNeedsActionCountProvider.future);
    expect(calls, 2);
    sub.close();
  });
}
