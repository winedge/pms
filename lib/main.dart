import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api/client.dart';
import 'data/live_store.dart';
import 'data/models.dart';
import 'data/push.dart';
import 'data/session.dart';
import 'data/store.dart';
import 'data/update.dart';
import 'ui/banner.dart';
import 'ui/client_app.dart';
import 'ui/login.dart';
import 'ui/shell.dart';

/// Set with --dart-define=PMS_API_URL=... Without it, the app is the preview
/// and needs no sign-in. A release build stops there: the failing cast is a
/// compile error that shows the text.
const _givenUrl = String.fromEnvironment('PMS_API_URL');
const _apiUrl = kReleaseMode && _givenUrl == ''
    ? 'PMS_API_URL is missing. Build with --dart-define=PMS_API_URL=<server address>, see PLAY-STORE.md'
          as Never
    : _givenUrl;

void main() {
  runApp(
    PmsApp(
      session: _apiUrl.isEmpty
          ? null
          : (Session(ApiClient(Uri.parse(_apiUrl)))..restore()),
    ),
  );
  if (_apiUrl.isNotEmpty) watchForUpdates();
}

/// The app with server records, or the preview with sample data when there is
/// no [session].
class PmsApp extends StatelessWidget {
  const PmsApp({super.key, this.store, this.session});

  /// Set by tests. The preview loads the bundled sample data.
  final PmsStore? store;
  final Session? session;

  @override
  Widget build(BuildContext context) {
    final session = this.session;
    return session == null
        ? _Preview(store)
        : SessionGate(
            session,
            signedIn: Builder(
              builder: (_) => session.me?.role == 'client'
                  ? ClientApp(session)
                  : _LiveApp(session),
            ),
          );
  }
}

/// One sign-in. Signing out removes it, with its records and open pages.
class _LiveApp extends StatefulWidget {
  const _LiveApp(this.session);
  final Session session;

  @override
  State<_LiveApp> createState() => _LiveAppState();
}

class _LiveAppState extends State<_LiveApp> {
  late final _store = LiveStore(widget.session)..refresh();
  late final _lifecycle = AppLifecycleListener(
    onResume: () {
      _store.refresh();
      _push.register();
    },
  );
  late final _push = Push(
    widget.session.api,
    onMessage: _showMessage,
    onOpen: _openRecord,
  );
  final _page = ValueNotifier(AppPage.home);
  final _navigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _push.start();
  }

  void _showMessage(PushMessage message) {
    // Chat messages come often and change no other record.
    message.record?.$1 == RecordType.room
        ? _store.refreshRooms()
        : _store.refresh();
    final overlay = _navigator.currentState?.overlay;
    if (overlay == null) return;
    showBanner(overlay, _store, message, onOpen: _openRecord);
  }

  /// The record may be new, so the records are reloaded first.
  Future<void> _openRecord((RecordType, String) record) async {
    await _store.refresh();
    if (!mounted) return;
    // The first load puts the pages on screen in the next frame.
    await WidgetsBinding.instance.endOfFrame;
    final context = _navigator.currentContext;
    if (context == null || !context.mounted) return;
    await open(context, recordPage(record.$1, record.$2));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _push.stop();
    hideBanner();
    _store.dispose();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, child) => _store.loaded
        ? child!
        : PmsMaterialApp(
            home: _store.problem == null
                ? const LoadingPage()
                : MessagePage(
                    _store.problem!,
                    action: 'Try again',
                    onPressed: _store.refresh,
                    onSignOut: widget.session.signOut,
                  ),
          ),
    child: AppScope(
      store: _store,
      page: _page,
      session: widget.session,
      child: PmsMaterialApp(navigator: _navigator, home: const Shell()),
    ),
  );
}

class _Preview extends StatefulWidget {
  const _Preview(this.store);
  final PmsStore? store;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  late PmsStore? _store = widget.store;
  final _page = ValueNotifier(AppPage.home);
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (_store == null) _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final text = await rootBundle.loadString('assets/sample.json');
      final store = PmsStore(jsonDecode(text));
      if (mounted) setState(() => _store = store);
    } catch (e, stack) {
      debugPrint('Sample data failed to load: $e\n$stack');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _page.dispose();
    if (widget.store == null) _store?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    if (store == null) {
      return PmsMaterialApp(
        home: Scaffold(
          body: Center(
            child: _failed
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text("The data couldn't be loaded."),
                      TextButton(
                        onPressed: _load,
                        child: const Text('Try again'),
                      ),
                    ],
                  )
                : const CircularProgressIndicator(semanticsLabel: 'Loading'),
          ),
        ),
      );
    }
    return AppScope(
      store: store,
      page: _page,
      child: const PmsMaterialApp(home: Shell()),
    );
  }
}
