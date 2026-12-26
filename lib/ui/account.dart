import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/client.dart';
import '../data/session.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Opens the policy in the browser. It is on the same site as the server.
Future<void> openPrivacyPolicy(BuildContext context, Session session) async {
  final page = session.api.baseUrl.resolve('/privacy.html');
  var opened = false;
  try {
    opened = await launchUrl(page, mode: LaunchMode.externalApplication);
  } on PlatformException {
    // No browser on this phone.
  }
  if (!opened && context.mounted) {
    showNote(context, 'The privacy policy is at $page');
  }
}

class DeleteAccountPage extends StatefulWidget {
  const DeleteAccountPage(this.session, {super.key});
  final Session session;

  @override
  State<DeleteAccountPage> createState() => _DeleteAccountPageState();
}

class _DeleteAccountPageState extends State<DeleteAccountPage> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // The sign-in page replaces this one when it is done.
      await widget.session.deleteAccount(_password.text);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: PageFrame(
      title: 'Delete my account',
      bottom: GlassButton(
        _busy ? 'Deleting…' : 'Delete my account',
        onPressed: _busy ? null : _delete,
      ),
      children: [
        Text(
          'This deletes the account for ${widget.session.me?.email ?? 'you'} '
          "straight away. It can't be undone.",
        ),
        const SizedBox(height: 16),
        const Text('Deleted', style: AppText.strong),
        const Text(
          'Your name, email, password, sign-ins and reminders. '
          'Notifications stop.',
        ),
        const SizedBox(height: 12),
        const Text('Kept', style: AppText.strong),
        const Text(
          'Work you added, under the name "Deleted user". Your open work moves '
          "to the project's lead or an admin.",
        ),
        Field(
          'Your password',
          TextFormField(
            controller: _password,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.password],
            validator: (v) => v!.isEmpty ? 'Please fill this in' : null,
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
      ],
    ),
  );
}
