import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// A client's request for a task, for the client and for admins.
class RequestCard extends StatelessWidget {
  const RequestCard(this.request, {super.key, this.actions});
  final TaskRequest request;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final r = request;
    return AppCard(
      title: r.title,
      trailing: Pill(
        r.status.label,
        tone: switch (r.status) {
          RequestStatus.pending => AppColors.amber,
          RequestStatus.approved => AppColors.emerald,
          RequestStatus.declined => AppColors.slate,
        },
      ),
      children: [
        Text(
          '${r.code} · ${r.projectName}\n'
          '${r.requester}, ${formatDateTime(r.createdAt)}',
          style: AppText.small,
        ),
        if (r.details != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(r.details!),
          ),
        if (r.reason != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('Reason: ${r.reason}'),
          ),
        ?actions,
      ],
    );
  }
}

/// Where admins decide on what clients asked for.
class RequestsPage extends StatelessWidget {
  const RequestsPage({super.key});

  Future<void> _decline(
    BuildContext context,
    PmsStore store,
    TaskRequest r,
  ) async {
    final reason = await askText(
      context,
      title: 'Decline ${r.code}',
      hint: 'The client can read the reason.',
      questions: const ['Reason'],
      action: 'Decline',
    );
    if (reason == null || !context.mounted) return;
    await attempt(context, () => store.declineRequest(r, reason.single));
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final waiting = store.waitingRequests;
    final decided = store.requests.where(
      (r) => r.status != RequestStatus.pending,
    );
    return PageFrame(
      title: 'Task requests',
      children: [
        if (waiting.isEmpty) const EmptyNote('No requests are waiting.'),
        for (final r in waiting)
          RequestCard(
            r,
            key: ValueKey(r.id),
            actions: Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  onPressed: store.busy
                      ? null
                      : () => _decline(context, store, r),
                  child: const Text('Decline'),
                ),
                TextButton(
                  onPressed: store.busy
                      ? null
                      : () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => _ApproveSheet(r),
                        ),
                  child: const Text('Approve'),
                ),
              ],
            ),
          ),
        for (final r in decided) RequestCard(r, key: ValueKey(r.id)),
      ],
    );
  }
}

class _ApproveSheet extends StatefulWidget {
  const _ApproveSheet(this.request);
  final TaskRequest request;

  @override
  State<_ApproveSheet> createState() => _ApproveSheetState();
}

class _ApproveSheetState extends State<_ApproveSheet> {
  var _ownerIds = <String>[];

  Future<void> _save(PmsStore store) async {
    final saved = await attempt(
      context,
      () => store.approveRequest(widget.request, _ownerIds),
    );
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Approve ${widget.request.code}', style: AppText.title),
            Field(
              'Who will do it?',
              PeoplePicker(
                store.membersOf(widget.request.projectId),
                onChanged: (v) => setState(() => _ownerIds = v),
              ),
            ),
            const EmptyNote('This creates a draft task in the project.'),
            GlassButton(
              'Approve and create task',
              onPressed: store.busy || _ownerIds.isEmpty
                  ? null
                  : () => _save(store),
            ),
          ],
        ),
      ),
    );
  }
}
