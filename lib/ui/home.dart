import 'dart:math';

import 'package:flutter/material.dart';

import '../data/models.dart';
import 'clients.dart';
import 'issues.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';
import 'work.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final two = twoColumns(context);
    final wide = MediaQuery.sizeOf(context).width >= PageFrame.wideWidth;
    final stacked = two && !wide;
    final hour = store.now.hour;
    final part = hour < 12 ? 'morning' : (hour < 17 ? 'afternoon' : 'evening');
    final demo = store.upcomingDemos.firstOrNull;
    final kpis = [
      _Kpi(
        stacked: stacked,
        value: store.openTasks.length,
        label: 'Open work',
        detail: 'Tasks with an owner and next step',
        onTap: () => goTo(context, AppPage.work),
      ),
      _Kpi(
        stacked: stacked,
        value: store.attention.length,
        label: 'Needs attention',
        detail: 'Review or decision required',
        onTap: () => goTo(context, AppPage.work),
      ),
      _Kpi(
        stacked: stacked,
        value: store.upcomingDemos.length,
        label: 'Next client demo',
        detail: demo == null
            ? 'Nothing planned'
            : '${formatDateTime(demo.startsAt)}\n${store.clientName(demo.clientId)}',
        onTap: () => demo == null
            ? goTo(context, AppPage.clients)
            : open(context, DemoPage(demo.id)),
      ),
    ];
    final lower = [const _Attention(), if (demo != null) _NextDemo(demo)];
    return PageFrame(
      title: 'Home',
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${formatDay(store.today)} · ${store.workspaceName}'
                  .toUpperCase(),
              style: AppText.eyebrow,
            ),
            const SizedBox(height: 6),
            Text('Good $part, ${store.me.firstName}.', style: AppText.greeting),
            const Text(
              'Your work, client commitments, and project handoffs in one clear view.',
              style: AppText.small,
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                foregroundColor: AppColors.emeraldDark,
              ),
              onPressed: () => goTo(context, AppPage.work),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.arrow_forward, size: 18),
              label: const Text('Open My Work'),
            ),
          ],
        ),
        _Hero(store.nextMove),
        two
            ? IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, k) in kpis.indexed) ...[
                      if (i > 0) const SizedBox(width: 20),
                      Expanded(child: k),
                    ],
                  ],
                ),
              )
            : Column(children: kpis),
        two
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: wide ? 155 : 100, child: lower.first),
                  if (lower.length > 1) ...[
                    const SizedBox(width: 20),
                    Expanded(flex: 100, child: lower.last),
                  ],
                ],
              )
            : Column(children: lower),
        const _TeamWork(),
      ],
    );
  }
}

/// The slow green waves. They stand still when the device asks for less motion.
class DriftingWaves extends StatefulWidget {
  const DriftingWaves({super.key});

  @override
  State<DriftingWaves> createState() => _DriftingWavesState();
}

class _DriftingWavesState extends State<DriftingWaves>
    with SingleTickerProviderStateMixin {
  late final _drift = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 20),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _drift.stop();
    } else if (!_drift.isAnimating) {
      _drift.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(painter: _WavesPainter(_drift)));
}

class _Hero extends StatelessWidget {
  const _Hero(this.task);
  final Task? task;

  @override
  Widget build(BuildContext context) {
    final task = this.task;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: AppColors.heroGradient,
        boxShadow: const [
          BoxShadow(
            color: Color(0x6B071915),
            blurRadius: 48,
            spreadRadius: -16,
            offset: Offset(0, 24),
          ),
        ],
      ),
      child: Stack(
        children: [
          const Positioned.fill(child: DriftingWaves()),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: const Color(0x1AFFFFFF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0x24FFFFFF)),
                      ),
                      child: const Icon(Icons.checklist, color: AppColors.mint),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'YOUR NEXT MOVE${task == null ? '' : ' · ${task.code}'}',
                            style: AppText.eyebrow.copyWith(
                              color: AppColors.mint,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            task?.title ?? "You're all caught up",
                            style: const TextStyle(
                              fontSize: 19,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                              color: AppColors.onDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    task?.nextAction ?? 'No open tasks are assigned to you.',
                    style: const TextStyle(color: AppColors.onDarkMuted),
                  ),
                ),
                GlassButton(
                  'Go to my tasks',
                  kind: ButtonKind.mint,
                  arrow: true,
                  onPressed: () => goTo(context, AppPage.work),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WavesPainter extends CustomPainter {
  const _WavesPainter(this.drift) : super(repaint: drift);
  final Animation<double> drift;

  // Fixed seed, so the 2.5% grain is the same on every frame.
  static final _random = Random(7);
  static final _grain = List.generate(
    1400,
    (_) => Offset(_random.nextDouble(), _random.nextDouble()),
  );

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(.64, -.6),
          radius: .9,
          colors: [AppColors.glow.withAlpha(0x47), AppColors.glow.withAlpha(0)],
        ).createShader(rect),
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = AppColors.glow.withAlpha(0x26);
    final t = Curves.easeInOut.transform(drift.value);
    final w = size.width, h = size.height;
    for (var i = 0; i < 4; i++) {
      final y = h * .7 + i * 14 - t * 10;
      canvas.drawPath(
        Path()
          ..moveTo(-20, y)
          ..cubicTo(w * .28 + t * 24, y - 70, w * .5, y + 60, w + 20, y - 50),
        line,
      );
    }
    final dot = Paint()..color = const Color(0x06FFFFFF);
    for (final p in _grain) {
      canvas.drawRect(Offset(p.dx * w, p.dy * h) & const Size(1.5, 1.5), dot);
    }
  }

  @override
  bool shouldRepaint(_WavesPainter old) => false;
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.value,
    required this.label,
    required this.detail,
    required this.onTap,
    required this.stacked,
  });
  final bool stacked;
  final int value;
  final String label, detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final number = TweenAnimationBuilder(
      tween: Tween(begin: 0.0, end: value.toDouble()),
      duration: motion(context, 650),
      curve: Curves.easeOut,
      builder: (_, v, _) => Text(
        '${v.round()}'.padLeft(2, '0'),
        semanticsLabel: '$value',
        style: const TextStyle(
          fontSize: 27,
          fontWeight: FontWeight.w600,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
    const arrow = Icon(Icons.chevron_right, size: 20, color: AppColors.slate);
    final words = [
      Text(label, style: AppText.strong),
      Text(detail, style: AppText.small),
    ];
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: cardShadow,
      ),
      child: Glass(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [number, arrow],
                        ),
                        const SizedBox(height: 4),
                        ...words,
                      ],
                    )
                  : Row(
                      children: [
                        number,
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: words,
                          ),
                        ),
                        const SizedBox(width: 8),
                        arrow,
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Attention extends StatelessWidget {
  const _Attention();

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final tasks = store.attention;
    final ids = {for (final t in tasks) t.id};
    final earlier = store.issues.where(
      (i) => i.resolved && i.relatedTaskIds.any(ids.contains),
    );
    return AppCard(
      title: 'Needs your attention',
      trailing: TextButton(
        onPressed: () => goTo(context, AppPage.work),
        child: const Text('All work'),
      ),
      children: [
        const Text(
          'Overdue, blocked or waiting for a review',
          style: AppText.small,
        ),
        if (tasks.isEmpty)
          const EmptyNote('Nothing needs attention right now.'),
        for (final t in tasks)
          CardRow(
            t.title,
            '${t.code} · ${store.ownersOf(t)}\nNext: ${t.nextAction ?? 'not set'}',
            pill: store.isOverdue(t)
                ? const Pill('Overdue', tone: AppColors.amber)
                : Pill.status(t.status),
            onTap: () => open(context, TaskPage(t.id)),
          ),
        for (final i in earlier)
          CardRow(
            i.title,
            '${i.code} · Solved before, may help',
            pill: const Pill('Resolved', tone: AppColors.emerald),
            onTap: () => open(context, IssuePage(i.id)),
          ),
      ],
    );
  }
}

class _NextDemo extends StatelessWidget {
  const _NextDemo(this.demo);
  final Demo demo;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final followUp = demo.followUpTaskId == null
        ? null
        : store.tasks.where((t) => t.id == demo.followUpTaskId).firstOrNull;
    return AppCard(
      title: 'Next client demo',
      children: [
        CardRow(
          store.clientName(demo.clientId),
          '${demo.code} · ${store.projectName(demo.projectId)}\n'
          '${formatDateTime(demo.startsAt)} (${demo.timeZone})\n'
          'Owner: ${store.nameOf(demo.ownerId)}',
          onTap: () => open(context, DemoPage(demo.id)),
        ),
        if (followUp != null)
          CardRow(
            'Follow-up: ${followUp.title}',
            '${followUp.code} · ${store.ownersOf(followUp)}',
            pill: DueLabel(store, followUp),
            onTap: () => open(context, TaskPage(followUp.id)),
          ),
      ],
    );
  }
}

class _TeamWork extends StatelessWidget {
  const _TeamWork();

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return AppCard(
      title: 'Team work in motion',
      children: [
        for (final t in store.openTasks)
          CardRow(
            t.title,
            '${t.code} · ${store.projectName(t.projectId)}\n'
            '${store.ownersOf(t)} · Next: ${t.nextAction ?? 'not set'}',
            pill: Pill.status(t.status),
            onTap: () => open(context, TaskPage(t.id)),
          ),
      ],
    );
  }
}
