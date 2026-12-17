import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/gssms_spacing.dart';
import '../../../auth/domain/models/user_session.dart';
import '../../../auth/domain/rbac.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../auth/presentation/widgets/permission_denied_view.dart';
import '../../../camc_breakdowns/presentation/controllers/camc_breakdown_controllers.dart';
import '../../../camc_breakdowns/presentation/screens/camc_breakdown_list_screen.dart';
import '../../../complaints/presentation/screens/complaint_list_screen.dart';
import '../../../deficiencies/presentation/controllers/deficiency_controllers.dart';
import '../../../deficiencies/presentation/screens/deficiency_list_screen.dart';
import '../../../inspections/presentation/screens/inspection_list_screen.dart';
import '../../../work_orders/presentation/screens/work_order_list_screen.dart';

/// Unified Work destination hosting role-permitted work streams:
/// - Work Orders (`maintenance.view`)
/// - Breakdowns (`complaints.view`)
/// - Inspections (`inspections.view`)
/// - Deficiencies (`assets.view`)
///
/// Uses an inline filter-pill row ([ChoiceChip]s) when multiple streams are permitted,
/// or renders the single permitted stream directly without tab chrome.
class WorkScreen extends ConsumerStatefulWidget {
  const WorkScreen({super.key, this.session});

  final UserSession? session;

  @override
  ConsumerState<WorkScreen> createState() => _WorkScreenState();
}

class _WorkScreenState extends ConsumerState<WorkScreen> {
  int _selectedIndex = 0;

  /// Streams are built together (IndexedStack), so a fetch that failed during
  /// startup would otherwise show as a stale error when the stream is opened.
  void _retryIfFailed(_WorkStreamItem item) {
    if (item.widget is DeficiencyListScreen &&
        ref.read(deficiencyListControllerProvider) is DeficiencyListError) {
      ref
          .read(deficiencyListControllerProvider.notifier)
          .fetchDeficiencies(forceRefresh: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveSession =
        widget.session ?? sessionFromAuth(ref.watch(authControllerProvider));

    final items = <_WorkStreamItem>[];

    if (canAccessDestination(effectiveSession, AppDestination.work) &&
        sessionAllows(effectiveSession, 'maintenance.view')) {
      items.add(const _WorkStreamItem(
        label: 'Job Works',
        icon: Icons.assignment_outlined,
        widget: WorkOrderListScreen(isEmbedded: true),
      ));
    }
    if (canAccessDestination(effectiveSession, AppDestination.complaints)) {
      items.add(const _WorkStreamItem(
        label: 'Breakdowns',
        icon: Icons.report_problem_outlined,
        widget: ComplaintListScreen(isEmbedded: true),
      ));
    }
    if (canAccessDestination(effectiveSession, AppDestination.inspections)) {
      items.add(const _WorkStreamItem(
        label: 'Inspections',
        icon: Icons.fact_check_outlined,
        widget: InspectionListScreen(isEmbedded: true),
      ));
    }
    if (canAccessDestination(effectiveSession, AppDestination.deficiencies)) {
      items.add(const _WorkStreamItem(
        label: 'Deficiencies',
        icon: Icons.rule_outlined,
        widget: DeficiencyListScreen(isEmbedded: true),
      ));
    }

    if (canAccessDestination(effectiveSession, AppDestination.camcBreakdowns)) {
      final pending = ref.watch(camcUnacknowledgedCountProvider) ?? 0;
      items.add(_WorkStreamItem(
        label: pending > 0 ? 'CAMC Breakdowns ($pending)' : 'CAMC Breakdowns',
        icon: Icons.build_circle_outlined,
        widget: const CamcBreakdownListScreen(isEmbedded: true),
      ));
    }

    if (items.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Work')),
        body: const PermissionDeniedView(),
      );
    }

    if (items.length == 1) {
      return Scaffold(
        body: items.first.widget,
      );
    }

    final currentIndex = _selectedIndex.clamp(0, items.length - 1);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Work Hub'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: GssmsSpacing.s16,
              vertical: GssmsSpacing.s8,
            ),
            child: Wrap(
              spacing: GssmsSpacing.s8,
              children: [
                for (int i = 0; i < items.length; i++)
                  ChoiceChip(
                    avatar: Icon(items[i].icon, size: 18),
                    label: Text(items[i].label),
                    selected: currentIndex == i,
                    showCheckmark: false,
                    onSelected: (selected) {
                      if (selected) {
                        setState(() => _selectedIndex = i);
                        _retryIfFailed(items[i]);
                      }
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: currentIndex,
              children: items.map((e) => e.widget).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkStreamItem {
  const _WorkStreamItem({
    required this.label,
    required this.icon,
    required this.widget,
  });

  final String label;
  final IconData icon;
  final Widget widget;
}
