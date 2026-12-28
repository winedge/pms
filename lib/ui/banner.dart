import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../brand.dart';
import '../data/models.dart';
import '../data/push.dart';
import '../data/store.dart';
import 'theme.dart';
import 'widgets.dart';

OverlayEntry? _current;

/// Plays the phone's own notification sound. Android only for now.
Future<void> _playAlert() async {
  try {
    await const MethodChannel('pms/alert').invokeMethod<void>('play');
  } on MissingPluginException {
    // iPhone and tests.
  } on PlatformException catch (e) {
    debugPrint('The alert sound could not be played: ${e.code}');
  }
}

/// Shows a notification that arrived while the app is open, as a card at the
/// top. A new one replaces the one before it.
void showBanner(
  OverlayState overlay,
  PmsStore store,
  PushMessage message, {
  required void Function((RecordType, String) record) onOpen,
}) {
  hideBanner();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Banner(
      store,
      message,
      onOpen: onOpen,
      onClosed: () {
        if (_current == entry) hideBanner();
      },
    ),
  );
  _current = entry;
  overlay.insert(entry);
  unawaited(_playAlert());
}

void hideBanner() {
  _current
    ?..remove()
    ..dispose();
  _current = null;
}

class _Banner extends StatefulWidget {
  const _Banner(
    this.store,
    this.message, {
    required this.onOpen,
    required this.onClosed,
  });
  final PmsStore store;
  final PushMessage message;
  final void Function((RecordType, String) record) onOpen;
  final VoidCallback onClosed;

  @override
  State<_Banner> createState() => _BannerState();
}

class _BannerState extends State<_Banner> with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(vsync: this);
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _slide.duration = motion(context, 350);
    if (_slide.isDismissed) _slide.forward();
    // Someone using a screen reader closes it themselves.
    _timer?.cancel();
    if (!MediaQuery.accessibleNavigationOf(context)) {
      _timer = Timer(const Duration(seconds: 6), _close);
    }
  }

  Future<void> _close() async {
    _timer?.cancel();
    await _slide.reverse();
    if (mounted) widget.onClosed();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _slide, curve: Curves.easeOutCubic);
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, -1.2),
            end: Offset.zero,
          ).animate(curve),
          child: Dismissible(
            key: ValueKey(widget.message),
            direction: DismissDirection.up,
            onDismissed: (_) => widget.onClosed(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: ListenableBuilder(
                  listenable: widget.store,
                  builder: (context, _) => _card(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card() {
    final (:text, :type, :record) = widget.message;
    final (icon, heading, color) = switch (type) {
      'reminder_due' => (Icons.alarm, 'Reminder', AppColors.mint),
      'task_assigned' => (
        Icons.assignment_ind_outlined,
        'New task for you',
        AppColors.mint,
      ),
      'review_needed' => (
        Icons.rate_review_outlined,
        'Needs your review',
        AppColors.mint,
      ),
      'war_room_mention' => (
        Icons.forum_outlined,
        'You were mentioned',
        AppColors.mint,
      ),
      'war_room_message' => (
        Icons.forum_outlined,
        'New message',
        AppColors.mint,
      ),
      'task_requested' => (
        Icons.move_to_inbox_outlined,
        'New task request',
        AppColors.mint,
      ),
      'comment_added' => (
        Icons.chat_bubble_outline,
        'New comment',
        AppColors.mint,
      ),
      'task_blocked' => (Icons.block, 'Blocked', AppColors.bannerWarning),
      _ => (Icons.notifications_none, brandName, AppColors.mint),
    };
    // The notification only has a code. The names are already in the app.
    final store = widget.store;
    final found = switch (record) {
      (RecordType.task, final id) =>
        store.tasks
            .where((t) => t.id == id)
            .map((t) => (t.code, t.title, t.projectId))
            .firstOrNull,
      (RecordType.issue, final id) =>
        store.issues
            .where((i) => i.id == id)
            .map((i) => (i.code, i.title, i.projectId))
            .firstOrNull,
      (RecordType.demo, final id) =>
        store.demos
            .where((d) => d.id == id)
            .map((d) => (d.code, d.title, d.projectId))
            .firstOrNull,
      (RecordType.request, final id) =>
        store.requests
            .where((r) => r.id == id)
            .map((r) => (r.code, r.title, r.projectId))
            .firstOrNull,
      // The text already names the room.
      (RecordType.room, _) || null => null,
    };
    void open() {
      widget.onClosed();
      widget.onOpen(record!);
    }

    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: AppColors.heroGradient,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.mint.withAlpha(0x40)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x4D091714),
              blurRadius: 28,
              spreadRadius: -6,
              offset: Offset(0, 14),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: record == null ? null : open,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: color.withAlpha(36),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(icon, size: 22, color: color),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (found == null ? heading : '$heading · ${found.$1}')
                              .toUpperCase(),
                          style: AppText.eyebrow.copyWith(color: color),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          found?.$2 ?? text,
                          // Enlarged text needs the second line.
                          maxLines:
                              MediaQuery.textScalerOf(context).scale(1) > 1.2
                              ? 2
                              : 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            letterSpacing: -.1,
                            fontWeight: FontWeight.w600,
                            color: AppColors.onDark,
                          ),
                        ),
                        if (found != null)
                          Text(
                            '${store.projectName(found.$3)} · Tap to open',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              letterSpacing: 0,
                              color: AppColors.bannerText,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss',
                    onPressed: _close,
                    icon: const Icon(
                      Icons.close,
                      size: 20,
                      color: AppColors.bannerText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
