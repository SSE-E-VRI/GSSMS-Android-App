import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gssms_mobile/core/theme/app_theme.dart';
import 'package:gssms_mobile/features/camc_breakdowns/data/camc_breakdown_repository.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/screens/camc_breakdown_detail_screen.dart';

/// Opened from a notification: loads one breakdown by id, then replaces itself
/// with the detail screen.
class CamcBreakdownByIdScreen extends ConsumerStatefulWidget {
  const CamcBreakdownByIdScreen({super.key, required this.callId});

  final int callId;

  @override
  ConsumerState<CamcBreakdownByIdScreen> createState() =>
      _CamcBreakdownByIdScreenState();
}

class _CamcBreakdownByIdScreenState
    extends ConsumerState<CamcBreakdownByIdScreen> {
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final item =
          await ref.read(camcBreakdownRepositoryProvider).get(widget.callId);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
          builder: (_) => CamcBreakdownDetailScreen(breakdown: item)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = mapCamcError(e).message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('CAMC Breakdown')),
      body: Center(
        child: error == null
            ? const CircularProgressIndicator()
            : Padding(
                padding: const EdgeInsets.all(GssmsSpacing.s16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.gssms.textSecondary)),
                    const SizedBox(height: GssmsSpacing.s16),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('Back'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
