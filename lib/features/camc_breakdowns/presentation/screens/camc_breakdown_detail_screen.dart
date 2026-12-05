import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gssms_mobile/core/theme/app_theme.dart';
import 'package:gssms_mobile/features/camc_breakdowns/data/camc_breakdown_repository.dart';
import 'package:gssms_mobile/features/camc_breakdowns/domain/models/camc_breakdown.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/controllers/camc_breakdown_controllers.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/screens/camc_breakdown_list_screen.dart';
import 'package:intl/intl.dart';

class CamcBreakdownDetailScreen extends ConsumerStatefulWidget {
  const CamcBreakdownDetailScreen({super.key, required this.breakdown});

  final CamcBreakdown breakdown;

  @override
  ConsumerState<CamcBreakdownDetailScreen> createState() =>
      _CamcBreakdownDetailScreenState();
}

class _CamcBreakdownDetailScreenState
    extends ConsumerState<CamcBreakdownDetailScreen> {
  late CamcBreakdown _item = widget.breakdown;
  bool _busy = false;
  String? _error;

  Future<void> _acknowledge() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Acknowledge breakdown?'),
        content: Text(
            'Confirm that your firm has received the call for ${_item.breakdownRef}. This can only be done once.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Acknowledge')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = await ref
          .read(camcBreakdownListProvider.notifier)
          .acknowledge(_item.id);
      if (!mounted) return;
      setState(() {
        _item = updated;
        _busy = false;
      });
    } catch (e) {
      final err = mapCamcError(e);
      if (!mounted) return;
      if (err.failure == CamcFailure.notFound) {
        ref.read(camcBreakdownListProvider.notifier).remove(_item.id);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(err.message)));
        Navigator.of(context).pop();
        return;
      }
      if (err.failure == CamcFailure.alreadyAcknowledged) {
        // Show who acknowledged it and refresh the row.
        unawaited(ref.read(camcBreakdownListProvider.notifier).refresh());
      }
      setState(() {
        _busy = false;
        _error = err.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = _item;
    final theme = Theme.of(context);
    final tokens = context.gssms;
    String failure() {
      final d =
          i.failureDate == null ? null : DateTime.tryParse(i.failureDate!);
      final date =
          d == null ? i.failureDate : DateFormat('dd MMM yyyy').format(d);
      final parts = [
        if (date != null) date,
        if (i.failureTime != null)
          i.failureTime!.substring(
              0, i.failureTime!.length >= 5 ? 5 : i.failureTime!.length),
      ];
      return parts.isEmpty ? '-' : parts.join(', ');
    }

    final rows = <MapEntry<String, String?>>[
      MapEntry('Breakdown', i.breakdownRef),
      MapEntry('Title', i.title),
      MapEntry('Description', i.description),
      MapEntry('Division', i.divisionName),
      MapEntry('Depot', i.depotName),
      MapEntry('Station', i.stationName),
      MapEntry('Asset', i.assetUniqueId),
      MapEntry('Asset type', i.assetTypeName),
      MapEntry('Asset category', i.assetCategoryName),
      MapEntry('Location', i.assetMicroLocation),
      MapEntry('Failure', failure()),
      MapEntry('Intimated', formatCamcDateTime(i.intimatedAt)),
      MapEntry('Intimation mode', i.intimationMode),
      MapEntry('Your complaint number', i.contractorComplaintNumber),
      MapEntry('Arrived',
          i.arrivedAt == null ? null : formatCamcDateTime(i.arrivedAt)),
      MapEntry('LOA number', i.loaNumber),
    ];

    final ackText = i.acknowledged
        ? (i.acknowledgedByMe
            ? 'Acknowledged by you at ${formatCamcDateTime(i.acknowledgedAt)}'
            : 'Acknowledged by ${i.acknowledgedByName ?? 'a colleague'} at ${formatCamcDateTime(i.acknowledgedAt)}')
        : null;

    return Scaffold(
      appBar: AppBar(title: Text(i.breakdownRef)),
      body: ListView(
        padding: const EdgeInsets.all(GssmsSpacing.s16),
        children: [
          for (final r in rows)
            if (r.value != null && r.value!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: GssmsSpacing.s12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.key,
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: tokens.textSecondary)),
                    Text(r.value!, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(GssmsSpacing.s16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: GssmsSpacing.s12),
                  child: Text(_error!,
                      key: const Key('camc_error'),
                      style: TextStyle(color: tokens.danger.foreground)),
                ),
              if (ackText != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: GssmsSpacing.s12),
                  child: Text(ackText,
                      key: const Key('camc_ack_text'),
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: tokens.success.foreground)),
                ),
              FilledButton(
                key: const Key('camc_acknowledge_button'),
                onPressed: (i.acknowledged || _busy) ? null : _acknowledge,
                child: _busy
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(i.acknowledged ? 'Acknowledged' : 'Acknowledge'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
