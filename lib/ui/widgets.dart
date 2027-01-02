import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'theme.dart';

/// Blurred translucent surface. Use it for tabs, summary tiles, the top bar
/// and search only; blur is too costly for every card.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 16,
    this.gradient,
    this.border = AppColors.specular,
    this.padding = EdgeInsets.zero,
  });
  final Widget child;
  final double radius;
  final Gradient? gradient;
  final Color border;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: shape,
            gradient: gradient,
            color: gradient == null ? AppColors.glass : null,
            border: Border.all(color: border),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// The transparent glass tabs. An [index] of -1 means nothing is chosen yet, so
/// every option is outlined.
class GlassTabs extends StatelessWidget {
  const GlassTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.trailing,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  /// Shown to the right of the tabs.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => trailing == null
      ? _tabs()
      : Row(
          spacing: 8,
          children: [
            Expanded(child: _tabs()),
            trailing!,
          ],
        );

  Widget _tabs() => LayoutBuilder(
    builder: (context, box) => Glass(
      radius: 17,
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x99FFFFFF), Color(0x3DFFFFFF)],
      ),
      child: SingleChildScrollView(
        // Keeps its place when a tab lays the page out differently.
        key: PageStorageKey(labels.first),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(4),
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: max(0, box.maxWidth - 10)),
          child: IntrinsicWidth(
            child: Row(
              children: [
                for (final (i, label) in labels.indexed)
                  Expanded(
                    flex: label.length + 3,
                    child: _tab(context, i, label),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _tab(BuildContext context, int i, String label) {
    final on = i == index;
    return Semantics(
      button: true,
      selected: on,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () => onChanged(i),
        child: AnimatedContainer(
          duration: motion(context, 150),
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          alignment: Alignment.center,
          margin: EdgeInsets.symmetric(horizontal: index < 0 ? 3 : 0),
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: on
                  ? AppColors.selectedLine
                  : index < 0
                  ? AppColors.fieldLine
                  : Colors.transparent,
            ),
            gradient: on
                ? const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xF2FFFFFF), AppColors.selectedEnd],
                  )
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: on ? FontWeight.w600 : FontWeight.w500,
              color: on ? AppColors.emeraldDark : AppColors.optionText,
            ),
          ),
        ),
      ),
    );
  }
}

/// Zero when the device asks for reduced motion.
Duration motion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

/// Entrance: 40 ms apart, fading in from 12 px below. [animate] is read once,
/// when the widget first appears.
class Rise extends StatelessWidget {
  const Rise(this.index, {super.key, this.animate = true, required this.child});
  final int index;
  final bool animate;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wait = min(index, 8) * 40;
    final total = 400 + wait;
    return TweenAnimationBuilder(
      tween: Tween(begin: animate ? 0.0 : 1.0, end: 1.0),
      duration: motion(context, total),
      curve: Interval(wait / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: child,
        ),
      ),
    );
  }
}

/// A thin bar that fills up. Always shown next to the figure in words.
class ProgressLine extends StatelessWidget {
  const ProgressLine(this.value, {super.key});
  final double value;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: TweenAnimationBuilder(
      tween: Tween(begin: 0.0, end: value),
      duration: motion(context, 650),
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => LinearProgressIndicator(
        value: v,
        minHeight: 7,
        borderRadius: BorderRadius.circular(5),
        backgroundColor: AppColors.slateSoft,
      ),
    ),
  );
}

enum ButtonKind { primary, plain, mint }

class GlassButton extends StatefulWidget {
  const GlassButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.kind = ButtonKind.primary,
    this.arrow = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final ButtonKind kind;
  final bool arrow;

  @override
  State<GlassButton> createState() => _GlassButtonState();
}

class _GlassButtonState extends State<GlassButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final colors = switch (widget.kind) {
      ButtonKind.primary => const [AppColors.primaryTop, AppColors.primaryEnd],
      ButtonKind.plain => const [Color(0xB3FFFFFF), Color(0x59FFFFFF)],
      ButtonKind.mint => const [AppColors.mint, AppColors.mint],
    };
    return AnimatedScale(
      scale: _down ? .98 : 1,
      duration: motion(context, 150),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: widget.kind == ButtonKind.plain
                ? AppColors.fieldLine
                : AppColors.primaryLine,
          ),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
          ),
        ),
        child: TextButton(
          onPressed: widget.onPressed,
          style: TextButton.styleFrom(
            foregroundColor: switch (widget.kind) {
              ButtonKind.primary => AppColors.primaryText,
              ButtonKind.plain => AppColors.text,
              ButtonKind.mint => AppColors.sidebar,
            },
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          child: Listener(
            onPointerDown: (_) => setState(() => _down = true),
            onPointerUp: (_) => setState(() => _down = false),
            onPointerCancel: (_) => setState(() => _down = false),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(widget.label, textAlign: TextAlign.center),
                ),
                if (widget.arrow)
                  AnimatedPadding(
                    duration: motion(context, 150),
                    padding: EdgeInsets.only(left: _down ? 12 : 8),
                    child: const Icon(Icons.arrow_forward, size: 18),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    this.title,
    this.trailing,
    this.onTap,
    this.highlight = false,
    required this.children,
  });
  final String? title;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool highlight;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 12),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      boxShadow: cardShadow,
    ),
    child: Material(
      color: const Color(0xEBFFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: highlight
            ? const BorderSide(color: AppColors.amber, width: 1.5)
            : const BorderSide(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(title!, style: AppText.heading),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

/// A tappable line inside a card.
class CardRow extends StatelessWidget {
  const CardRow(this.title, this.detail, {super.key, this.pill, this.onTap});
  final String title, detail;
  final Widget? pill;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppText.strong),
                if (detail.isNotEmpty) Text(detail, style: AppText.small),
              ],
            ),
          ),
          if (pill != null)
            Container(
              constraints: const BoxConstraints(maxWidth: 158),
              padding: const EdgeInsets.only(left: 8),
              child: pill,
            ),
          if (onTap != null)
            const Icon(Icons.chevron_right, size: 20, color: AppColors.slate),
        ],
      ),
    ),
  );
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.tone = AppColors.slate, this.icon});
  Pill.status(TaskStatus s, {super.key, this.icon})
    : label = s.label,
      tone = switch (s) {
        TaskStatus.inProgress || TaskStatus.done => AppColors.emerald,
        TaskStatus.blocked => AppColors.amber,
        _ => AppColors.slate,
      };
  final String label;
  final Color tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (background, text) = switch (tone) {
      AppColors.emerald => (AppColors.mintSoft, AppColors.emeraldDark),
      AppColors.amber => (AppColors.amberSoft, AppColors.amberText),
      _ => (AppColors.slateSoft, AppColors.slateText),
    };
    final words = Text(
      label,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: text),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: icon == null
          ? words
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                words,
                Icon(icon, size: 16, color: text),
              ],
            ),
    );
  }
}

/// The due date, always in words so colour is never the only sign.
class DueLabel extends StatelessWidget {
  const DueLabel(this.store, this.task, {super.key});
  final PmsStore store;
  final Task task;

  @override
  Widget build(BuildContext context) {
    final due = store.dueOf(task);
    if (due == null) return const Pill('Needs date', tone: AppColors.amber);
    if (store.isOverdue(task)) {
      return Pill('Overdue · ${formatDay(due)}', tone: AppColors.amber);
    }
    return Text(
      due == store.today && task.isOpen ? 'Due today' : 'Due ${formatDay(due)}',
      style: AppText.small,
    );
  }
}

class Facts extends StatelessWidget {
  const Facts(this.facts, {super.key});
  final Map<String, String> facts;

  @override
  Widget build(BuildContext context) => AppCard(
    children: [
      for (final e in facts.entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: Text(
                  e.key,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
              Expanded(flex: 5, child: Text(e.value)),
            ],
          ),
        ),
    ],
  );
}

class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Text(text, textAlign: TextAlign.center, style: AppText.small),
  );
}

class Field extends StatelessWidget {
  /// The label is also the key, so a field keeps its value when others above it
  /// come or go.
  Field(this.label, this.child, {Key? key})
    : super(key: key ?? ValueKey(label));
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: AppText.strong),
        const SizedBox(height: 6),
        Semantics(label: label, child: child),
      ],
    ),
  );
}

/// Chooses one of [people]. Says so while the list is still loading.
class PersonPicker extends StatelessWidget {
  const PersonPicker(
    this.people, {
    super.key,
    this.required = true,
    required this.onChanged,
  });
  final bool required;
  final List<Person> people;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    isExpanded: true,
    validator: required ? notEmpty : null,
    disabledHint: const Text('Choose a project first, or wait a moment'),
    items: [
      for (final p in people)
        DropdownMenuItem(value: p.id, child: Text(p.name)),
    ],
    onChanged: people.isEmpty ? null : onChanged,
  );
}

/// Any number of people, as chips. [chosen] is who it starts with.
class PeoplePicker extends StatelessWidget {
  const PeoplePicker(
    this.people, {
    super.key,
    this.chosen = const [],
    this.required = true,
    required this.onChanged,
  });
  final bool required;
  final List<Person> people;
  final List<String> chosen;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) => FormField<List<String>>(
    initialValue: chosen,
    validator: (v) => required && v!.isEmpty ? 'Choose at least one' : null,
    builder: (field) => InputDecorator(
      decoration: InputDecoration(errorText: field.errorText),
      child: people.isEmpty
          ? const Text('Choose a project first, or wait a moment')
          : Wrap(
              spacing: 8,
              children: [
                for (final p in people)
                  FilterChip(
                    label: Text(p.name),
                    selected: field.value!.contains(p.id),
                    onSelected: (on) {
                      final now = [
                        for (final id in field.value!)
                          if (id != p.id) id,
                        if (on) p.id,
                      ];
                      field.didChange(now);
                      onChanged(now);
                    },
                  ),
              ],
            ),
    ),
  );
}

/// A day from [first] on, or a day and time later than [after] or earlier than
/// [before].
class DayField extends StatelessWidget {
  const DayField(
    this.first, {
    super.key,
    this.required = true,
    this.withTime = false,
    this.after,
    this.before,
    this.value,
    required this.onChanged,
  });
  final DateTime first;
  final DateTime? after, before, value;
  final bool required, withTime;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) => FormField<DateTime>(
    initialValue: value,
    validator: (v) => v == null
        ? (required ? 'Please fill this in' : null)
        : after != null && !v.isAfter(after!)
        ? 'Please choose a time in the future'
        : before != null && !v.isBefore(before!)
        ? 'Please choose a time in the past'
        : null,
    builder: (field) => InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final day = withTime
            ? await pickDateTime(context, first, until: before)
            : await showDatePicker(
                context: context,
                initialDate: field.value ?? first,
                firstDate: first,
                lastDate: DateTime(first.year + 2),
              );
        if (day == null || !field.mounted) return;
        field.didChange(day);
        onChanged(day);
      },
      child: InputDecorator(
        isEmpty: field.value == null,
        decoration: InputDecoration(
          hintText: withTime ? 'Choose a day and time' : 'Choose a day',
          errorText: field.errorText,
          suffixIcon: const Icon(Icons.event, size: 20),
        ),
        child: field.value == null
            ? null
            : Text(
                withTime
                    ? formatDateTime(field.value!)
                    : formatDay(field.value!),
              ),
      ),
    ),
  );
}

/// How many working days a task takes.
class DaysPicker extends StatelessWidget {
  const DaysPicker({
    super.key,
    this.required = true,
    this.value,
    required this.onChanged,
  });
  final bool required;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
    initialValue: value,
    isExpanded: true,
    validator: (v) => v == null && required ? 'Please fill this in' : null,
    items: [
      for (final n in {1, 2, 3, 4, 5, 10, 15, 20, ?value}.toList()..sort())
        DropdownMenuItem(value: n, child: Text(n == 1 ? '1 day' : '$n days')),
    ],
    onChanged: onChanged,
  );
}

String? notEmpty(String? v) =>
    (v ?? '').trim().isEmpty ? 'Please fill this in' : null;

void showNote(BuildContext context, String text) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

/// Picks a day, then a time. Null if the user cancels either.
/// With [until], the days before it instead of the days from [from] on.
Future<DateTime?> pickDateTime(
  BuildContext context,
  DateTime from, {
  DateTime? until,
}) async {
  final day = await showDatePicker(
    context: context,
    initialDate: until ?? from,
    firstDate: until == null ? from : DateTime(until.year - 2),
    lastDate: until ?? DateTime(from.year + 2),
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: const TimeOfDay(hour: 9, minute: 0),
  );
  if (time == null) return null;
  return DateTime(day.year, day.month, day.day, time.hour, time.minute);
}

/// Asks for one or more required texts. Null if the user cancels.
Future<List<String>?> askText(
  BuildContext context, {
  required String title,
  required List<String> questions,
  String action = 'Save',
  String? hint,
  String initial = '',
  int? maxLength,
}) {
  final answers = List.filled(questions.length, initial);
  return showDialog<List<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(hint, style: AppText.small),
              ),
            for (final (i, question) in questions.indexed)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 14),
                child: TextFormField(
                  initialValue: initial,
                  autofocus: i == 0,
                  maxLength: maxLength,
                  maxLines: maxLength == null ? null : 1,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(labelText: question),
                  onChanged: (v) => update(() => answers[i] = v.trim()),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: answers.any((a) => a.isEmpty)
                ? null
                : () => Navigator.pop(context, answers),
            child: Text(action),
          ),
        ],
      ),
    ),
  );
}
