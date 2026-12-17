import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gssms_mobile/core/theme/app_theme.dart';
import 'package:gssms_mobile/core/widgets/status_chip.dart';
import 'package:gssms_mobile/features/camc_breakdowns/data/camc_breakdown_repository.dart';
import 'package:gssms_mobile/features/camc_breakdowns/domain/models/camc_breakdown.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/controllers/camc_breakdown_controllers.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/screens/camc_breakdown_detail_screen.dart';
import 'package:intl/intl.dart';

String formatCamcDateTime(DateTime? value) => value == null
    ? '-'
    : DateFormat('dd MMM yyyy, hh:mm a').format(value.toLocal());

/// CAMC breakdowns the contract staff member's firm was called for.
class CamcBreakdownListScreen extends ConsumerWidget {
  const CamcBreakdownListScreen({super.key, this.isEmbedded = false});

  final bool isEmbedded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(camcBreakdownListProvider);
    final body = async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => _ErrorView(
        message:
            e is CamcBreakdownException ? e.message : mapCamcError(e).message,
        onRetry: () => ref.invalidate(camcBreakdownListProvider),
      ),
      data: (items) => RefreshIndicator(
        onRefresh: () => ref.read(camcBreakdownListProvider.notifier).refresh(),
        child: items.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 120),
                  Center(child: Text('No CAMC breakdowns need your attention')),
                ],
              )
            : ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(GssmsSpacing.s16),
                itemCount: items.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: GssmsSpacing.s8),
                itemBuilder: (_, i) => _CamcCard(item: items[i]),
              ),
      ),
    );
    return Scaffold(
      appBar: isEmbedded ? null : AppBar(title: const Text('CAMC Breakdowns')),
      body: body,
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(GssmsSpacing.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 48, color: context.gssms.textSecondary),
            const SizedBox(height: GssmsSpacing.s12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: GssmsSpacing.s12),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class _CamcCard extends StatelessWidget {
  const _CamcCard({required this.item});
  final CamcBreakdown item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final where = [
      if (item.stationName != null) item.stationName!,
      if (item.assetUniqueId != null) item.assetUniqueId!,
    ].join(' - ');
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(GssmsRadius.r12),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CamcBreakdownDetailScreen(breakdown: item),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(GssmsSpacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(item.breakdownRef,
                        style: theme.textTheme.titleSmall),
                  ),
                  item.acknowledged
                      ? const StatusChip(
                          label: 'Acknowledged',
                          tone: GssmsTone.success,
                          icon: Icons.check_circle_outline)
                      : const StatusChip(
                          label: 'New',
                          tone: GssmsTone.warning,
                          icon: Icons.notifications_active_outlined),
                ],
              ),
              if (item.title != null) ...[
                const SizedBox(height: GssmsSpacing.s4),
                Text(item.title!, style: theme.textTheme.bodyMedium),
              ],
              if (where.isNotEmpty) ...[
                const SizedBox(height: GssmsSpacing.s4),
                Text(where, style: theme.textTheme.bodySmall),
              ],
              const SizedBox(height: GssmsSpacing.s4),
              Text('Intimated ${formatCamcDateTime(item.intimatedAt)}',
                  style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}
