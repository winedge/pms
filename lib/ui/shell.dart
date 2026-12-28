import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../brand.dart';
import '../api/client.dart';
import '../data/models.dart';
import '../data/session.dart';
import '../data/store.dart';
import 'account.dart';
import 'clients.dart';
import 'comments.dart';
import 'create.dart';
import 'effort.dart';
import 'home.dart';
import 'issues.dart';
import 'projects.dart';
import 'reminders.dart';
import 'reports.dart';
import 'requests.dart';
import 'start_here.dart';
import 'theme.dart';
import 'timeline.dart';
import 'widgets.dart';
import 'work.dart';
import 'attachments.dart';
import 'war_room.dart';

Widget recordPage(RecordType type, String id) => switch (type) {
  RecordType.task => TaskPage(id),
  RecordType.issue => IssuePage(id),
  RecordType.demo => DemoPage(id),
  RecordType.request => const RequestsPage(),
  RecordType.room => RoomPage(id),
};

enum AppPage {
  home('Home', Icons.home_outlined, 'My workspace'),
  work('My Work', Icons.checklist, 'My workspace'),
  projects('Projects', Icons.folder_outlined, 'Delivery'),
  timeline('Timeline', Icons.calendar_today_outlined, 'Delivery'),
  rooms('War Rooms', Icons.forum_outlined, 'Delivery'),
  clients('Clients & Demos', Icons.people_outline, 'Clients'),
  issues('Issues & History', Icons.error_outline, 'Records'),
  reports('Reports', Icons.bar_chart, 'Records'),
  start('Start here', Icons.explore_outlined, 'Getting started');

  const AppPage(this.label, this.icon, this.group);
  final String label, group;
  final IconData icon;

  /// The pages this person has.
  static List<AppPage> of(PmsStore store) => [
    for (final p in values)
      if (p != rooms || store.warRooms) p,
  ];
}

class AppScope extends InheritedNotifier<PmsStore> {
  const AppScope({
    super.key,
    required PmsStore store,
    required this.page,
    this.session,
    required super.child,
  }) : super(notifier: store);
  final ValueNotifier<AppPage> page;

  /// Null in the preview, which has no server.
  final Session? session;

  static Session? sessionOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.session;

  static PmsStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// For use outside build: does not rebuild when the store changes.
  static PmsStore read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static ValueNotifier<AppPage> pageOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.page;
}

/// Opens a main page, closing any detail pages above it.
void goTo(BuildContext context, AppPage page) {
  final target = AppScope.pageOf(context);
  Navigator.of(context).popUntil((r) => r.isFirst);
  target.value = page;
}

/// Runs an action and shows its message if it fails. True when it worked.
Future<bool> attempt(
  BuildContext context,
  Future<void> Function() action,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    return true;
  } on ApiException catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}

/// Keeps a record's history, comments and files loaded while [child] shows.
class RecordScope extends StatefulWidget {
  const RecordScope(this.type, this.id, {super.key, required this.child});
  final RecordType type;
  final String id;
  final Widget child;

  @override
  State<RecordScope> createState() => _RecordScopeState();
}

class _RecordScopeState extends State<RecordScope> {
  PmsStore? _store;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store ??= AppScope.of(context)..openRecord(widget.type, widget.id);
  }

  @override
  void dispose() {
    _store?.closeRecord(widget.type, widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Shown when an open record was removed, or this person lost access to it.
class GonePage extends StatelessWidget {
  const GonePage({super.key});

  @override
  Widget build(BuildContext context) => const PageFrame(
    title: 'Not available',
    children: [EmptyNote('This record is no longer available to you.')],
  );
}

Future<T?> open<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

class Shell extends StatelessWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context) {
    final page = AppScope.pageOf(context);
    return ValueListenableBuilder(
      valueListenable: page,
      builder: (context, value, _) => PopScope(
        canPop: value == AppPage.home,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) page.value = AppPage.home;
        },
        child: switch (value) {
          AppPage.home => const HomePage(),
          AppPage.work => const WorkPage(),
          AppPage.projects => const ProjectsPage(),
          AppPage.timeline => const TimelinePage(),
          AppPage.rooms => const WarRoomsPage(),
          AppPage.clients => const ClientsPage(),
          AppPage.issues => const IssuesPage(),
          AppPage.reports => const ReportsPage(),
          AppPage.start => const StartHerePage(),
        },
      ),
    );
  }
}

/// Whether cards fit side by side: an open folding phone, or a tablet. Large
/// text needs the full width for longer.
bool twoColumns(BuildContext context) {
  final screen = MediaQuery.sizeOf(context).width;
  final width = screen >= PageFrame.wideWidth ? screen - 260 : screen;
  return width / MediaQuery.textScalerOf(context).scale(1) >= 600;
}

/// Frame shared by every screen: sidebar or drawer, glass top bar, content.
class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.title,
    this.children = const [],
    this.body,
    this.bottom,
    this.autoRefresh,
  });

  /// Reloads what this page shows, every five seconds.
  final Future<void> Function()? autoRefresh;
  final String title;
  final List<Widget> children;

  /// Fills the page in place of the scrolling [children].
  final Widget? body;
  final Widget? bottom;

  static const wideWidth = 1024.0;

  @override
  Widget build(BuildContext context) {
    // A client login has no main pages to choose from.
    final forClient = AppScope.of(context).forClient;
    final wide = !forClient && MediaQuery.sizeOf(context).width >= wideWidth;
    final isDetail = ModalRoute.of(context)?.isFirst == false;
    // Only a room fills the page with a [body].
    final chat =
        !forClient &&
        AppScope.of(context).warRooms &&
        body == null &&
        context.findAncestorWidgetOfExactType<WarRoomsPage>() == null;
    final scaffold = Scaffold(
      extendBodyBehindAppBar: true,
      drawer: wide || isDetail || forClient
          ? null
          : const Drawer(
              width: 290,
              backgroundColor: AppColors.sidebar,
              child: Sidebar(),
            ),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        // The bar has a fixed height, so its text only grows a little.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: _TopBar(title: title, isDetail: isDetail, wide: wide),
        ),
      ),
      bottomNavigationBar: bottom == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: bottom,
                  ),
                ),
              ),
            ),
      // Typing on a small phone needs the room.
      floatingActionButton: chat && MediaQuery.viewInsetsOf(context).bottom == 0
          ? const _ChatButton()
          : null,
      backgroundColor: Colors.transparent,
      body: Builder(
        builder: (context) {
          final inset = MediaQuery.paddingOf(context);
          return LayoutBuilder(
            builder: (context, box) {
              final side = max(wide ? 36.0 : 16.0, (box.maxWidth - 1240) / 2);
              if (body case final body?) {
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    side + inset.left,
                    inset.top + 16,
                    side + inset.right,
                    inset.bottom + 12,
                  ),
                  child: body,
                );
              }
              return _Content(
                padding: EdgeInsets.fromLTRB(
                  side + inset.left,
                  inset.top + 16,
                  side + inset.right,
                  // The last card can scroll clear of the chat button.
                  inset.bottom + (chat ? 88 : 32),
                ),
                children: children,
              );
            },
          );
        },
      ),
    );
    return Stack(
      children: [
        const Positioned.fill(child: _Backdrop()),
        if (autoRefresh case final reload?) AutoRefresh(reload),
        Row(
          children: [
            if (wide)
              const SizedBox(
                width: 260,
                child: Material(color: AppColors.sidebar, child: Sidebar()),
              ),
            // The key keeps the page's state when the sidebar comes or goes.
            // Clipped, so the task board can't slide over the sidebar.
            Expanded(
              key: const ValueKey('page'),
              child: ClipRect(child: scaffold),
            ),
          ],
        ),
      ],
    );
  }
}

/// The chat in the corner of every page, as on the website.
class _ChatButton extends StatelessWidget {
  const _ChatButton();

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final unread = store.unreadMessages;
    return Stack(
      children: [
        AutoRefresh(store.refreshRooms),
        FloatingActionButton(
          tooltip: 'Chat, $unread unread',
          backgroundColor: AppColors.emerald,
          foregroundColor: Colors.white,
          onPressed: () => open(context, const WarRoomsPage()),
          child: ExcludeSemantics(
            child: Badge(
              isLabelVisible: unread > 0,
              backgroundColor: AppColors.amberText,
              label: Text(unread > 99 ? '99+' : '$unread'),
              child: const Icon(Icons.forum_outlined),
            ),
          ),
        ),
      ],
    );
  }
}

/// The scrolling content. Cards rise in when a page opens or its tab changes,
/// and stay still while scrolling.
class _Content extends StatefulWidget {
  const _Content({required this.padding, required this.children});
  final EdgeInsets padding;
  final List<Widget> children;

  @override
  State<_Content> createState() => _ContentState();
}

class _ContentState extends State<_Content> {
  final _shown = Stopwatch()..start();
  final _scroll = ScrollController();
  bool? _two;

  static int? _tabOf(_Content content) => switch (content.children) {
    [final GlassTabs tabs, ...] => tabs.index,
    _ => null,
  };

  /// Cards that repeat in a list, in an order that matters. A plain card in a
  /// list has a key.
  static bool _isRecord(Widget w) =>
      w is TaskCard ||
      w is DemoCard ||
      w is IssueCard ||
      w is RequestCard ||
      (w is AppCard && w.key != null);

  static bool _isCard(Widget w) =>
      _isRecord(w) ||
      w is AppCard ||
      w is Facts ||
      w is AttachmentsCard ||
      w is CommentsCard ||
      w is EffortCard;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final two = twoColumns(context);
    if (_two != null && _two != two) _keepPlace();
    _two = two;
  }

  /// Opening a folding phone changes the page's length, so this keeps the same
  /// part of it in view.
  void _keepPlace() {
    if (!_scroll.hasClients || _scroll.position.maxScrollExtent == 0) return;
    final part = _scroll.offset / _scroll.position.maxScrollExtent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(part.clamp(0.0, 1.0) * _scroll.position.maxScrollExtent);
    });
  }

  @override
  void didUpdateWidget(_Content old) {
    super.didUpdateWidget(old);
    if (_tabOf(old) != _tabOf(widget)) _shown.reset();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The children, with cards side by side when there is room. A list of
  /// records reads across. Other cards fill two columns, each read downwards,
  /// so cards of different heights leave no holes.
  List<Widget> _rows(bool two) {
    final tab = _tabOf(widget);
    final all = widget.children;
    final rows = <Widget>[];
    void add(int i, Widget child, Key key) => rows.add(
      Rise(
        i,
        key: key,
        animate: _shown.elapsedMilliseconds < 500,
        child: child,
      ),
    );
    for (var i = 0; i < all.length;) {
      final child = all[i];
      final cards = two
          ? all.skip(i).takeWhile(_isCard).toList()
          : const <Widget>[];
      if (cards.length < 2) {
        // A new key per tab restarts the entrance, except for the tabs
        // themselves and for children with a key of their own.
        add(i, child, child.key ?? ValueKey(i == 0 ? 0 : (tab, i)));
        i++;
        continue;
      }
      final take = cards.every(_isRecord) ? 2 : cards.length;
      final left = (take + 1) ~/ 2;
      add(
        i,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            for (final column in [
              all.sublist(i, i + left),
              all.sublist(i + left, i + take),
            ])
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: column,
                ),
              ),
          ],
        ),
        ValueKey((tab, 'cards', i)),
      );
      i += take;
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final children = [
      if (store.problem case final problem?)
        Semantics(
          key: const ValueKey('problem'),
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppCard(
              highlight: true,
              children: [
                Text(problem),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: store.refresh,
                    child: const Text('Try again'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ..._rows(_two!),
    ];
    const physics = AlwaysScrollableScrollPhysics();
    // A lazy list forgets fields that scroll away, with their values and
    // checks, so a form is built whole. It also stays easy to read: not wide.
    final list = widget.children.any((c) => c is Field)
        ? SingleChildScrollView(
            controller: _scroll,
            padding: widget.padding,
            physics: physics,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: widget.children.any(_isCard)
                      ? double.infinity
                      : 640,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          )
        : ListView(
            controller: _scroll,
            padding: widget.padding,
            physics: physics,
            children: children,
          );
    if (!store.live) return list;
    return RefreshIndicator(
      onRefresh: store.refresh,
      edgeOffset: widget.padding.top,
      child: list,
    );
  }
}

/// Shows what others changed, every five seconds. It waits while a form or
/// dialog is open, while something is being saved and while the app is hidden.
class AutoRefresh extends StatefulWidget {
  const AutoRefresh(this.reload, {super.key});
  final Future<void> Function() reload;

  @override
  State<AutoRefresh> createState() => _AutoRefreshState();
}

class _AutoRefreshState extends State<AutoRefresh> {
  late final Timer _timer;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  Future<void> _refresh() async {
    final app = WidgetsBinding.instance.lifecycleState;
    final store = AppScope.read(context);
    if (_running || store.busy || ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    if (app != null && app != AppLifecycleState.resumed) return;
    // On a slow connection, the next one waits for this one.
    _running = true;
    try {
      await widget.reload();
    } finally {
      _running = false;
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Soft green light behind the content, so the glass has something to blur.
class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    Widget glow(Alignment at, Color color) => DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: at,
          radius: .9,
          colors: [color, color.withAlpha(0)],
        ),
      ),
    );
    return ColoredBox(
      color: AppColors.canvas,
      child: Stack(
        fit: StackFit.expand,
        children: [
          glow(
            const Alignment(.9, -.75),
            AppColors.glow.withAlpha(isN2n ? 0x2A : 0x5C),
          ),
          glow(
            const Alignment(-1, -.05),
            AppColors.glowDeep.withAlpha(isN2n ? 0x14 : 0x33),
          ),
          glow(
            const Alignment(1, .9),
            AppColors.mint.withAlpha(isN2n ? 0x22 : 0x4D),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.isDetail,
    required this.wide,
  });
  final String title;
  final bool isDetail, wide;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final due = store.forClient ? 0 : store.dueReminderCount;
    return Glass(
      radius: 0,
      border: AppColors.line,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: [
              const SizedBox(width: 4),
              if (isDetail)
                const BackButton()
              else if (!wide && !store.forClient)
                IconButton(
                  tooltip: 'Open menu',
                  icon: const Icon(Icons.menu),
                  onPressed: () => Scaffold.of(context).openDrawer(),
                ),
              if (wide || (store.forClient && !isDetail))
                const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        wide ? 'Workspace  ›  $title' : title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.heading,
                      ),
                    ),
                    Text(
                      store.busy
                          ? 'Saving…'
                          : store.live
                          ? store.workspaceName
                          : wide
                          ? 'All names, metrics, and dates are sample data'
                          : 'Sample data',
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (!store.forClient) ...[
                IconButton(
                  tooltip: 'Search pages and actions',
                  icon: const Icon(Icons.search),
                  onPressed: () => showDialog<void>(
                    context: context,
                    barrierColor: const Color(0x73091714),
                    builder: (_) => SearchDialog(pageContext: context),
                  ),
                ),
                IconButton(
                  tooltip: 'Reminders, $due due',
                  icon: Badge(
                    isLabelVisible: due > 0,
                    backgroundColor: AppColors.amberText,
                    label: Text('$due'),
                    child: const Icon(Icons.notifications_outlined),
                  ),
                  onPressed: () => open(context, const RemindersPage()),
                ),
              ],
              Padding(
                padding: const EdgeInsets.only(left: 4, right: 14),
                child: const _Avatar(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The signed-in person. Opens the sign-out menu when the server is in use.
class _Avatar extends StatelessWidget {
  const _Avatar();

  @override
  Widget build(BuildContext context) {
    final session = AppScope.sessionOf(context);
    final name = session?.me?.name ?? AppScope.of(context).me.name;
    final picture = CircleAvatar(
      radius: 16,
      backgroundColor: AppColors.heroMid,
      child: Text(
        initialsOf(name),
        textScaler: TextScaler.noScaling,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.mint,
        ),
      ),
    );
    if (session == null) {
      return Semantics(
        label: 'Signed in as $name',
        excludeSemantics: true,
        child: picture,
      );
    }
    return PopupMenuButton<void>(
      tooltip: 'Signed in as $name',
      itemBuilder: (_) => [
        PopupMenuItem(enabled: false, child: Text(name)),
        PopupMenuItem(onTap: session.signOut, child: const Text('Sign out')),
        PopupMenuItem(
          onTap: () => openPrivacyPolicy(context, session),
          child: const Text('Privacy policy'),
        ),
        PopupMenuItem(
          onTap: () => open(context, DeleteAccountPage(session)),
          child: const Text('Delete my account'),
        ),
      ],
      child: SizedBox.square(dimension: 44, child: Center(child: picture)),
    );
  }
}

class Sidebar extends StatelessWidget {
  const Sidebar({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final current = AppScope.pageOf(context).value;
    final pages = AppPage.of(store);
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 20, 14, 16),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Image.asset(
                brandLogo,
                width: menuLogoSize.width,
                height: menuLogoSize.height,
                semanticLabel: brandCompany,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 8, 8, 18),
            child: Text(
              'PMS WORKSPACE',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: .9,
                color: AppColors.onDarkMuted,
              ),
            ),
          ),
          PopupMenuButton<void>(
            tooltip: 'Choose workspace',
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                checked: true,
                child: Text(store.workspaceName),
              ),
            ],
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0x0DFFFFFF),
                border: Border.all(color: AppColors.darkLine),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: AppColors.mint,
                    child: Text(
                      store.workspaceMonogram,
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.sidebar,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          store.workspaceName,
                          style: AppText.strong.copyWith(
                            color: AppColors.onDark,
                          ),
                        ),
                        Text(
                          store.live ? 'Workspace' : 'Sample data',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.onDarkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.expand_more, color: AppColors.onDarkMuted),
                ],
              ),
            ),
          ),
          for (final (i, page) in pages.indexed) ...[
            if (i == 0 || pages[i - 1].group != page.group)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 18, 12, 4),
                child: Text(
                  page.group.toUpperCase(),
                  style: AppText.eyebrow.copyWith(color: AppColors.onDarkMuted),
                ),
              ),
            _NavItem(
              page,
              active: page == current,
              count: page == AppPage.rooms ? store.unreadMessages : 0,
            ),
          ],
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem(this.page, {required this.active, required this.count});
  final AppPage page;
  final bool active;

  /// Unread messages.
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: active,
    button: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        Scaffold.maybeOf(context)?.closeDrawer();
        goTo(context, page);
      },
      child: Ink(
        height: 46,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? AppColors.navLine : Colors.transparent,
          ),
          gradient: active
              ? LinearGradient(
                  colors: [
                    AppColors.glowDeep.withAlpha(0x2E),
                    AppColors.glowDeep.withAlpha(0x0A),
                  ],
                )
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 3,
              height: 24,
              margin: const EdgeInsets.only(right: 10),
              color: active ? AppColors.mint : Colors.transparent,
            ),
            Icon(
              page.icon,
              size: 20,
              color: active ? AppColors.mint : AppColors.navText,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                page.label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? AppColors.onDark : AppColors.navText,
                ),
              ),
            ),
            if (count > 0)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Badge(
                  backgroundColor: AppColors.amberText,
                  label: Text('$count', semanticsLabel: '$count unread'),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class SearchDialog extends StatefulWidget {
  const SearchDialog({super.key, required this.pageContext});

  /// The page that opened the search, used to navigate after it closes.
  final BuildContext pageContext;

  @override
  State<SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<SearchDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final page = widget.pageContext;
    final all = <(String, String, VoidCallback)>[
      for (final p in AppPage.of(store)) (p.label, 'Page', () => goTo(page, p)),
      for (final r in store.reminders.where(store.isDue))
        (
          r.text,
          'Reminder · ${formatDateTime(r.at)}',
          () => open(page, recordPage(r.type, r.recordId)),
        ),
      if (store.canCreateProjects)
        ('New project', 'Action', () => open(page, const NewProjectPage())),
      if (store.projects.any((p) => p.canAddDemo))
        ('New demo', 'Action', () => open(page, const NewDemoPage())),
      if (store.projects.any((p) => p.allows('contribute')))
        ('New task', 'Action', () => open(page, const NewTaskPage())),
      if (store.projects.any((p) => p.allows('contribute')))
        ('New issue', 'Action', () => open(page, const NewIssuePage())),
    ];
    final query = _query.trim().toLowerCase();
    final found = all.where((e) => e.$1.toLowerCase().contains(query)).toList();
    void choose(VoidCallback action) {
      Navigator.of(context).pop();
      action();
    }

    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(14, 72, 14, 24),
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Glass(
          radius: 20,
          padding: const EdgeInsets.all(14),
          gradient: const LinearGradient(
            colors: [Color(0xF0FFFFFF), Color(0xE0FFFFFF)],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  autofocus: true,
                  textInputAction: TextInputAction.go,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search pages and actions',
                  ),
                  onChanged: (v) => setState(() => _query = v),
                  onSubmitted: (_) {
                    if (found.isNotEmpty) choose(found.first.$3);
                  },
                ),
                Flexible(
                  child: found.isEmpty
                      ? const EmptyNote('Nothing matches. Try another word.')
                      : ListView(
                          shrinkWrap: true,
                          children: [
                            for (final (title, detail, action) in found)
                              CardRow(
                                title,
                                detail,
                                onTap: () => choose(action),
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
}
