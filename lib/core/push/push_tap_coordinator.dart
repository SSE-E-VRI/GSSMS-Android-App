import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/controllers/auth_controller.dart';
import '../../features/auth/presentation/controllers/auth_state.dart';
import '../../features/camc_breakdowns/presentation/controllers/camc_breakdown_controllers.dart';
import '../../features/camc_breakdowns/presentation/screens/camc_breakdown_by_id_screen.dart';
import 'push_messaging.dart';
import 'push_navigation.dart';

/// Wires push taps to navigation. Owned by the app widget; testable on its own.
class PushTapCoordinator {
  PushTapCoordinator({
    required this.container,
    required this.navigatorKey,
    required this.messengerKey,
  });

  final ProviderContainer container;
  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalKey<ScaffoldMessengerState> messengerKey;

  final List<StreamSubscription<Object?>> _subs = [];
  final List<ProviderSubscription<Object?>> _listeners = [];
  bool _disposed = false;

  void start() {
    final push = container.read(pushMessagingProvider);
    _listeners
      ..add(container.listen<AuthState>(
          authControllerProvider, (_, __) => _maybeNavigate()))
      ..add(container.listen<int?>(
          pendingPushTargetProvider, (_, __) => _maybeNavigate()));
    _subs
      ..add(push.onOpenedApp.listen((tap) {
        _setTarget(tap.callId);
        _refreshList();
      }))
      ..add(push.onForegroundMessage.listen(_onForeground));
    unawaited(_loadInitial(push));
  }

  Future<void> _loadInitial(PushMessaging push) async {
    try {
      final tap = await push.getInitialTap();
      if (tap != null && !_disposed) _setTarget(tap.callId);
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    for (final l in _listeners) {
      l.close();
    }
  }

  void _setTarget(int id) =>
      container.read(pendingPushTargetProvider.notifier).set(id);

  bool get _isContractStaff {
    final auth = container.read(authControllerProvider);
    return auth is Authenticated &&
        auth.session.isContractStaff &&
        !auth.session.mustChangePassword;
  }

  void _refreshList() {
    if (!_isContractStaff) return;
    if (!container.exists(camcBreakdownListProvider)) return;
    unawaited(container.read(camcBreakdownListProvider.notifier).refresh());
  }

  void _onForeground(PushTap tap) {
    if (!_isContractStaff) return;
    _refreshList();
    final messenger = messengerKey.currentState;
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('New CAMC breakdown'),
        action: SnackBarAction(
          label: 'Open',
          onPressed: () => _setTarget(tap.callId),
        ),
      ));
  }

  void _maybeNavigate() {
    if (_disposed) return;
    final id = container.read(pendingPushTargetProvider);
    if (id == null) return;
    final auth = container.read(authControllerProvider);
    if (auth is! Authenticated) return; // keep until a qualifying login
    if (auth.session.mustChangePassword) return;
    container.read(pendingPushTargetProvider.notifier).clear();
    if (!auth.session.isContractStaff) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      final current = container.read(authControllerProvider);
      if (current is! Authenticated || !current.session.isContractStaff) return;
      navigatorKey.currentState?.push(MaterialPageRoute<void>(
          builder: (_) => CamcBreakdownByIdScreen(callId: id)));
    });
    // A tap while the app is idle may not trigger a rebuild; ask for a frame.
    WidgetsBinding.instance.ensureVisualUpdate();
  }
}
