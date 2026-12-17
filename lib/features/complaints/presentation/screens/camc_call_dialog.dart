import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gssms_mobile/core/network/api_error.dart';
import 'package:gssms_mobile/features/auth/domain/rbac.dart';
import 'package:gssms_mobile/features/complaints/domain/models/camc_draft.dart';
import 'package:gssms_mobile/features/complaints/domain/models/complaint.dart';
import 'package:gssms_mobile/features/complaints/presentation/controllers/complaint_controllers.dart';
import 'package:intl/intl.dart';

class CamcCallDialog extends ConsumerStatefulWidget {
  const CamcCallDialog({super.key, required this.complaint});
  final Complaint complaint;

  @override
  ConsumerState<CamcCallDialog> createState() => _CamcCallDialogState();
}

class _CamcCallDialogState extends ConsumerState<CamcCallDialog> {
  late final draft = CamcDraft(widget.complaint.camcCall);
  bool saving = false;
  String? error;
  final cleared = <String, DateTime>{};

  Future<void> save() async {
    if (saving) return;
    setState(() => error = draft.validate(DateTime.now()));
    if (error != null) return;
    setState(() => saving = true);
    try {
      final saved = await ref.read(complaintRepositoryProvider).saveCamcCall(
          widget.complaint.id, draft.payload,
          update: draft.original != null);
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = userFacingError(e);
        });
      }
    }
  }

  Widget timeRow(String label, DateTime? value, ValueChanged<DateTime?> change,
      {bool locked = false}) {
    return Row(children: [
      Expanded(
          child: TextButton(
        onPressed: locked
            ? null
            : () async {
                final now = DateTime.now();
                final initial = value ?? now;
                final day = await showDatePicker(
                    context: context,
                    initialDate: initial.isAfter(now) ? now : initial,
                    firstDate: DateTime(1900),
                    lastDate: now);
                if (!mounted || day == null) return;
                final time = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.fromDateTime(initial));
                if (!mounted || time == null) return;
                setState(() => change(DateTime(
                    day.year, day.month, day.day, time.hour, time.minute)));
              },
        style: TextButton.styleFrom(alignment: AlignmentDirectional.centerStart),
        child: Text(value == null
            ? 'Set $label'
            : '${label[0].toUpperCase()}${label.substring(1)}\n'
                '${DateFormat('dd MMM yyyy, hh:mm a').format(value)}'),
      )),
      if (!locked && value == null && cleared.containsKey(label))
        TextButton(
            onPressed: () => setState(() => change(cleared.remove(label))),
            child: const Text('Undo'))
      else if (!locked && value == null)
        TextButton(
            onPressed: () => setState(() => change(DateTime.now())),
            child: const Text('Now')),
      if (!locked && value != null)
        IconButton(
            tooltip: 'Clear $label',
            icon: const Icon(Icons.clear),
            onPressed: () => setState(() {
                  cleared[label] = value;
                  change(null);
                })),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final allowed = canRecordCamc(sessionOf(ref), widget.complaint);
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: Text(draft.original == null
            ? 'Record contractor call'
            : 'Update contractor call'),
        content: SingleChildScrollView(
            child: AbsorbPointer(
                absorbing: saving,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Use local time. Saving requires a connection.'),
                    timeRow('notification', draft.notified,
                        (v) => draft.notified = v),
                    DropdownButtonFormField<String>(
                      initialValue: draft.mode,
                      decoration:
                          const InputDecoration(labelText: 'Contact method'),
                      items: [
                        for (final entry in {
                          '': 'Unspecified',
                          'PHONE': 'Phone',
                          'EMAIL': 'Email',
                          'APP': 'App',
                          if (!const ['', 'PHONE', 'EMAIL', 'APP']
                              .contains(draft.mode))
                            draft.mode: draft.mode
                        }.entries)
                          DropdownMenuItem(
                              value: entry.key, child: Text(entry.value)),
                      ],
                      onChanged: (v) => setState(() => draft.mode = v ?? ''),
                    ),
                    TextFormField(
                        initialValue: draft.number,
                        maxLength: 50,
                        decoration: const InputDecoration(
                            labelText: 'Contractor reference'),
                        onChanged: (v) => setState(() => draft.number = v)),
                    timeRow('arrival', draft.arrived, (v) => draft.arrived = v),
                    timeRow('restoration', draft.restored,
                        (v) => draft.restored = v,
                        locked: draft.original?.hasOpenPause == true),
                    if (draft.original?.hasOpenPause == true)
                      const Text(
                          'End the open pause on the web before recording restoration.'),
                    if (draft.correcting)
                      TextFormField(
                          initialValue: draft.reason,
                          decoration: const InputDecoration(
                              labelText: 'Reason for correction'),
                          onChanged: (v) => draft.reason = v),
                    if (error != null)
                      Text(error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                  ],
                ))),
        actions: [
          TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: saving || !allowed ? null : save,
              child: Text(saving ? 'Saving…' : 'Save call')),
        ],
      ),
    );
  }
}
