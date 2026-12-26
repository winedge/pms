import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Hours spent on a finished task or a resolved issue. Someone else reviews
/// them before they count.
class EffortCard extends StatelessWidget {
  const EffortCard(this.type, this.recordId, {super.key, this.product});
  final RecordType type;
  final String recordId;

  /// Known for an issue. For a task it is asked.
  final String? product;

  Future<void> _review(
    BuildContext context,
    PmsStore store,
    Effort e, {
    required bool accept,
  }) async {
    final reason = await askText(
      context,
      title: accept ? 'Accept these hours' : 'Reject these hours',
      questions: const ['Reason'],
      action: accept ? 'Accept' : 'Reject',
    );
    if (reason == null || !context.mounted) return;
    await attempt(
      context,
      () => store.reviewEffort(e, accept: accept, reason: reason.single),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final logs = store.effortOn(recordId);
    return AppCard(
      title: 'Work hours',
      trailing: TextButton(
        onPressed: () => open(context, LogHoursPage(type, recordId, product)),
        child: const Text('Log hours'),
      ),
      children: [
        if (logs.isEmpty) const EmptyNote('No hours logged yet.'),
        for (final e in logs) ...[
          CardRow(
            '${e.hoursText} · ${e.workType}',
            [
              e.note,
              '${store.nameOf(e.submitterId)} · ${formatDateTime(e.at)}',
              if (e.reviewReason != null)
                '${store.nameOf(e.reviewerId)}: ${e.reviewReason}',
            ].join('\n'),
            pill: switch (e.status) {
              EffortStatus.pending => const Pill(
                'Waiting for review',
                tone: AppColors.amber,
              ),
              EffortStatus.verified => const Pill(
                'Accepted',
                tone: AppColors.emerald,
              ),
              EffortStatus.rejected => const Pill('Rejected'),
            },
          ),
          if (e.canReview)
            OverflowBar(
              children: [
                TextButton(
                  onPressed: () => _review(context, store, e, accept: false),
                  child: const Text('Reject'),
                ),
                TextButton(
                  onPressed: () => _review(context, store, e, accept: true),
                  child: const Text('Accept'),
                ),
              ],
            ),
        ],
      ],
    );
  }
}

class LogHoursPage extends StatefulWidget {
  const LogHoursPage(this.type, this.recordId, this.product, {super.key});
  final RecordType type;
  final String recordId;
  final String? product;

  @override
  State<LogHoursPage> createState() => _LogHoursPageState();
}

class _LogHoursPageState extends State<LogHoursPage> {
  final _form = GlobalKey<FormState>();
  final _hours = TextEditingController();
  final _note = TextEditingController();
  final _workType = TextEditingController();
  final _component = TextEditingController();
  late final _product = TextEditingController(text: widget.product);
  WorkSize? _size;

  @override
  void dispose() {
    for (final c in [_hours, _note, _workType, _component, _product]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Some keyboards only offer a comma.
  double? get _value =>
      double.tryParse(_hours.text.trim().replaceAll(',', '.'));

  Future<void> _save(PmsStore store) async {
    if (!_form.currentState!.validate()) return;
    final saved = await attempt(
      context,
      () => store.logEffort(
        widget.type,
        widget.recordId,
        hours: _value!,
        note: _note.text.trim(),
        workType: _workType.text.trim(),
        component: _component.text.trim(),
        product: _product.text.trim(),
        size: _size!,
      ),
    );
    if (!saved || !mounted) return;
    showNote(context, 'Hours sent for review');
    Navigator.pop(context);
  }

  Widget _text(String label, TextEditingController c, {String? hint}) => Field(
    label,
    TextFormField(
      controller: c,
      validator: notEmpty,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(hintText: hint),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return Form(
      key: _form,
      child: PageFrame(
        title: 'Log hours',
        bottom: GlassButton(
          'Send for review',
          onPressed: store.busy ? null : () => _save(store),
        ),
        children: [
          Field(
            'Hours',
            TextFormField(
              controller: _hours,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (_) => switch (_value) {
                final v? when v >= 0.25 && v <= 500 => null,
                _ => 'Enter 0.25 to 500 hours',
              },
              decoration: const InputDecoration(hintText: 'For example 1.5'),
            ),
          ),
          _text('What did you do?', _note),
          _text(
            'Type of work',
            _workType,
            hint: 'For example design or bug fix',
          ),
          if (widget.product == null) _text('Product', _product),
          _text('Component', _component, hint: 'For example payments'),
          Field(
            'Size of the work',
            DropdownButtonFormField<WorkSize>(
              isExpanded: true,
              validator: (v) => v == null ? 'Please fill this in' : null,
              items: [
                for (final s in WorkSize.values)
                  DropdownMenuItem(value: s, child: Text(s.label)),
              ],
              onChanged: (v) => _size = v,
            ),
          ),
        ],
      ),
    );
  }
}
