import 'dart:math';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';
import 'work.dart';

/// List or board, as two icons beside the tabs.
class ViewSwitch extends StatelessWidget {
  const ViewSwitch({super.key, required this.board, required this.onChanged});
  final bool board;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 17,
    gradient: const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0x99FFFFFF), Color(0x3DFFFFFF)],
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (asBoard, icon, label) in const [
            (false, Icons.view_agenda_outlined, 'Show as list'),
            (true, Icons.view_kanban_outlined, 'Show as board'),
          ])
            Semantics(
              selected: board == asBoard,
              child: IconButton(
                tooltip: label,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                    side: board == asBoard
                        ? const BorderSide(color: Color(0x6B10B981))
                        : BorderSide.none,
                  ),
                  backgroundColor: board == asBoard
                      ? const Color(0xE6E3FBF0)
                      : null,
                  foregroundColor: board == asBoard
                      ? AppColors.emeraldDark
                      : AppColors.textSecondary,
                ),
                icon: Icon(icon, size: 20),
                onPressed: () => onChanged(asBoard),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Tasks in one column per status. Hold a card and drag it to change its
/// status, or use the menu on the card. Cancelled tasks are only in the list.
class TaskBoard extends StatefulWidget {
  const TaskBoard(this.tasks, {super.key});
  final Iterable<Task> tasks;

  static const statuses = {
    TaskStatus.draft: Color(0xFF64748B),
    TaskStatus.ready: Color(0xFF2563EB),
    TaskStatus.inProgress: Color(0xFF00875A),
    TaskStatus.needsReview: Color(0xFF7C3AED),
    TaskStatus.blocked: Color(0xFFD97706),
    TaskStatus.done: Color(0xFF0F766E),
  };

  @override
  State<TaskBoard> createState() => _TaskBoardState();
}

class _TaskBoardState extends State<TaskBoard> {
  static const _gap = 12.0;
  ScrollController? _scroll;
  EdgeDraggingAutoScroller? _edge;
  Task? _dragged;

  void _drop() {
    _edge?.stopAutoScroll();
    setState(() => _dragged = null);
  }

  @override
  void dispose() {
    _edge?.stopAutoScroll();
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final last = DateTime(9999);
    final tasks = widget.tasks.toList()
      ..sort(
        (a, b) => (store.dueOf(a) ?? last).compareTo(store.dueOf(b) ?? last),
      );
    final columns = {
      for (final s in TaskBoard.statuses.keys)
        s: tasks.where((t) => t.status == s).toList(),
    };
    final count = columns.length;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: LayoutBuilder(
        builder: (context, box) {
          final fits = (box.maxWidth - _gap * (count - 1)) / count;
          final narrow = fits < 200;
          // On a phone, the next column shows a little, so people swipe.
          final width = narrow ? min(300.0, box.maxWidth * .84) : fits;
          final step = width + _gap;
          final end = max(0.0, step * count - _gap - box.maxWidth);
          // Opens where the work is, not on an empty column.
          final first = columns.values.toList().indexWhere((c) => c.isNotEmpty);
          final scroll = _scroll ??= ScrollController(
            initialScrollOffset: min(max(0, first) * step, end),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (narrow) ...[
                _Statuses(columns, scroll, step),
                const SizedBox(height: 10),
              ],
              Semantics(
                container: true,
                label: 'Task board, scrolls sideways',
                child: SingleChildScrollView(
                  controller: scroll,
                  physics: _Snap(step, () => _dragged == null),
                  scrollDirection: Axis.horizontal,
                  // Columns run on to the edge of the screen.
                  clipBehavior: Clip.none,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: max(
                        240,
                        MediaQuery.sizeOf(context).height - 330,
                      ),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: _gap,
                        children: [
                          for (final MapEntry(:key, :value) in columns.entries)
                            SizedBox(
                              width: width,
                              child: _column(key, value, width),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _column(TaskStatus status, List<Task> tasks, double width) {
    final color = TaskBoard.statuses[status]!;
    final dragged = _dragged;
    final allowed = dragged != null && dragged.next.contains(status);
    final closed = dragged != null && !allowed && dragged.status != status;
    return DragTarget<Task>(
      onWillAcceptWithDetails: (d) => d.data.next.contains(status),
      onAcceptWithDetails: (d) =>
          changeStatus(context, AppScope.read(context), d.data, status),
      builder: (context, over, _) => AnimatedOpacity(
        duration: motion(context, 150),
        opacity: closed ? .4 : 1,
        child: AnimatedContainer(
          duration: motion(context, 150),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: color.withAlpha(allowed ? 255 : 40),
              width: over.isEmpty ? 1 : 2,
            ),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, .5],
              colors: over.isEmpty
                  ? [
                      Color.alphaBlend(
                        color.withAlpha(34),
                        const Color(0xD9FFFFFF),
                      ),
                      const Color(0x99FFFFFF),
                    ]
                  : List.filled(
                      2,
                      Color.alphaBlend(color.withAlpha(50), Colors.white),
                    ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
                child: Row(
                  spacing: 8,
                  children: [
                    _Dot(color),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(status.label, style: AppText.heading),
                      ),
                    ),
                    Text(
                      '${tasks.length}',
                      semanticsLabel: tasks.length == 1
                          ? '1 task'
                          : '${tasks.length} tasks',
                      style: AppText.small,
                    ),
                  ],
                ),
              ),
              if (tasks.isEmpty)
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        allowed ? 'Drop here' : 'No tasks',
                        style: AppText.small,
                      ),
                    ),
                  ),
                ),
              for (final t in tasks) _card(t, width - 22),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(Task t, double width) {
    final card = _BoardCard(t);
    if (t.next.isEmpty) return KeyedSubtree(key: ValueKey(t.id), child: card);
    return Builder(
      key: ValueKey(t.id),
      builder: (context) => LongPressDraggable<Task>(
        data: t,
        maxSimultaneousDrags: 1,
        feedback: Transform.rotate(
          angle: .03,
          child: SizedBox(width: width, child: card),
        ),
        childWhenDragging: Opacity(opacity: .35, child: card),
        onDragStarted: () {
          _edge = EdgeDraggingAutoScroller(
            Scrollable.of(context, axis: Axis.horizontal),
            velocityScalar: 12,
          );
          setState(() => _dragged = t);
        },
        // Columns off the screen come into view near its edge.
        onDragUpdate: (d) => _edge?.startAutoScrollIfNecessary(
          Rect.fromCenter(center: d.globalPosition, width: 120, height: 1),
        ),
        onDragEnd: (_) => _drop(),
        child: card,
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// Every status with its number of tasks. Tapping one brings its column in.
class _Statuses extends StatefulWidget {
  const _Statuses(this.columns, this.scroll, this.step);
  final Map<TaskStatus, List<Task>> columns;
  final ScrollController scroll;
  final double step;

  @override
  State<_Statuses> createState() => _StatusesState();
}

class _StatusesState extends State<_Statuses> {
  late final _keys = [for (final _ in widget.columns.keys) GlobalKey()];
  late int _shown = (widget.scroll.initialScrollOffset / widget.step).round();

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_follow);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    final shown = (widget.scroll.offset / widget.step).round();
    if (shown == _shown || shown < 0 || shown >= _keys.length) return;
    setState(() => _shown = shown);
    _reveal();
  }

  /// Keeps the chip of the column on screen in view.
  void _reveal() {
    final chip = _keys[_shown].currentContext;
    if (!mounted || chip == null) return;
    // Only the chips move, not the page they are on.
    Scrollable.of(chip).position.ensureVisible(
      chip.findRenderObject()!,
      alignment: .5,
      duration: motion(context, 200),
    );
  }

  void _show(int i) {
    final to = min(i * widget.step, widget.scroll.position.maxScrollExtent);
    final time = motion(context, 300);
    time == Duration.zero
        ? widget.scroll.jumpTo(to)
        : widget.scroll.animateTo(
            to,
            duration: time,
            curve: Curves.easeOutCubic,
          );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    clipBehavior: Clip.none,
    child: Row(
      spacing: 8,
      children: [
        for (final (i, MapEntry(:key, :value))
            in widget.columns.entries.indexed)
          _chip(i, key, value.length),
      ],
    ),
  );

  Widget _chip(int i, TaskStatus s, int n) {
    final color = TaskBoard.statuses[s]!;
    final on = i == _shown;
    return Semantics(
      key: _keys[i],
      button: true,
      selected: on,
      label: '${s.label}, $n',
      onTap: () => _show(i),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => _show(i),
        child: AnimatedContainer(
          duration: motion(context, 150),
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: on ? Colors.white : const Color(0x73FFFFFF),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: on ? color : AppColors.line),
          ),
          child: Row(
            spacing: 7,
            children: [
              _Dot(color),
              Text(
                s.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              Text('$n', style: AppText.small),
            ],
          ),
        ),
      ),
    );
  }
}

class _BoardCard extends StatelessWidget {
  const _BoardCard(this.task);
  final Task task;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final due = store.dueOf(task);
    final moves = task.next.where(TaskBoard.statuses.containsKey);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: cardShadow,
      ),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => open(context, TaskPage(task.id)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 2, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${task.code} · ${store.projectName(task.projectId)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.small,
                        ),
                      ),
                      if (moves.isNotEmpty)
                        PopupMenuButton<TaskStatus>(
                          tooltip: 'Change status, now ${task.status.label}',
                          icon: const Icon(
                            Icons.more_horiz,
                            size: 20,
                            color: AppColors.textSecondary,
                          ),
                          onSelected: (s) =>
                              changeStatus(context, store, task, s),
                          itemBuilder: (_) => [
                            for (final s in moves)
                              PopupMenuItem(
                                value: s,
                                child: Row(
                                  spacing: 10,
                                  children: [
                                    _Dot(TaskBoard.statuses[s]!),
                                    Text(s.label),
                                  ],
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      Text(
                        task.title,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.35,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _owners(store),
                          if (due == null || store.isOverdue(task))
                            DueLabel(store, task)
                          else
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 5,
                              children: [
                                const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 13,
                                  color: AppColors.textSecondary,
                                ),
                                Flexible(
                                  child: Text(
                                    due == store.today && task.isOpen
                                        ? 'Today'
                                        : formatDay(due),
                                    semanticsLabel: 'Due ${formatDay(due)}',
                                    style: AppText.small,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A picture for each owner, then the name, or first names when several.
  Widget _owners(PmsStore store) {
    final names = task.ownerIds.map(store.nameOf).toList();
    final text = names.length > 1
        ? names.map((n) => n.split(' ').first).join(', ')
        : store.ownersOf(task);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (names.isEmpty)
          _picture(
            const Icon(Icons.person_outline, size: 14, color: AppColors.mint),
          ),
        for (final name in names.take(3))
          Align(
            widthFactor: name == names.first ? 1 : .75,
            alignment: Alignment.centerRight,
            child: _picture(
              Text(
                initialsOf(name),
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.mint,
                ),
              ),
            ),
          ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            text,
            semanticsLabel: 'Owned by ${store.ownersOf(task)}',
            style: AppText.small,
          ),
        ),
      ],
    );
  }

  /// The white edge keeps overlapping pictures apart.
  static Widget _picture(Widget child) => CircleAvatar(
    radius: 13,
    backgroundColor: Colors.white,
    child: ExcludeSemantics(
      child: CircleAvatar(
        radius: 12,
        backgroundColor: const Color(0xFF0D332A),
        child: child,
      ),
    ),
  );
}

/// Comes to rest with a column at the edge, not halfway through one.
class _Snap extends ScrollPhysics {
  const _Snap(this.step, this.active, {super.parent});
  final double step;

  /// Off while a card is held, so the columns stay still under it.
  final bool Function() active;

  @override
  _Snap applyTo(ScrollPhysics? ancestor) =>
      _Snap(step, active, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange || !active()) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final way = velocity.abs() < tolerance.velocity ? 0 : velocity.sign * .5;
    final to = ((position.pixels / step + way).roundToDouble() * step).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((to - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      to,
      velocity,
      tolerance: tolerance,
    );
  }
}
