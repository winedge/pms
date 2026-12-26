import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Files on one task or issue.
class AttachmentsCard extends StatelessWidget {
  const AttachmentsCard(
    this.type,
    this.recordId, {
    super.key,
    this.canChange = true,
  });
  final bool canChange;
  final RecordType type;
  final String recordId;

  Future<void> _add(BuildContext context, PmsStore store) async {
    try {
      final files = await FilePicker.pickFiles();
      final tooBig = <String>[];
      for (final f in files) {
        final size = await f.length();
        const limit = PmsStore.maxAttachmentBytes;
        final bytes = (size ?? 0) > limit ? null : await f.readAsBytes();
        if (bytes == null || bytes.length > limit) {
          tooBig.add(f.name);
        } else {
          if (!context.mounted) return;
          final saved = await attempt(
            context,
            () => store.attach(type, recordId, f.name, bytes),
          );
          if (!saved) return;
        }
      }
      if (tooBig.isNotEmpty && context.mounted) {
        showNote(context, 'Over 10 MB, not added: ${tooBig.join(', ')}');
      }
    } catch (e, stack) {
      debugPrint('Attaching a file failed: ${e.runtimeType}\n$stack');
      if (context.mounted) {
        showNote(context, "That file couldn't be added. Please try again.");
      }
    }
  }

  Future<void> _remove(
    BuildContext context,
    PmsStore store,
    Attachment a,
  ) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this file?'),
        content: Text(a.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!(yes ?? false) || !context.mounted) return;
    await attempt(context, () => store.removeAttachment(a));
  }

  /// Shows a picture, or saves another kind of file where the user chooses.
  Future<void> _open(BuildContext context, PmsStore store, Attachment a) =>
      attempt(context, () async {
        final bytes = await store.download(a);
        if (!context.mounted) return;
        if (a.isImage) return _preview(context, a.name, bytes);
        final saved = await FilePicker.saveFile(fileName: a.name, bytes: bytes);
        if (saved != null && context.mounted) {
          showNote(context, '${a.name} saved');
        }
      });

  Future<void> _preview(BuildContext context, String name, Uint8List bytes) =>
      showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: InteractiveViewer(
                  child: Image.memory(
                    bytes,
                    semanticLabel: name,
                    errorBuilder: (_, _, _) =>
                        const EmptyNote("This picture can't be shown."),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final files = store.attachmentsFor(recordId);
    return AppCard(
      title: 'Attachments',
      trailing: !canChange
          ? null
          : TextButton.icon(
              onPressed: () => _add(context, store),
              icon: const Icon(Icons.attach_file, size: 18),
              label: const Text('Add files'),
            ),
      children: [
        if (files.isEmpty) const EmptyNote('No files yet.'),
        for (final a in files)
          Row(
            children: [
              if (a.isImage && a.bytes != null)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      a.bytes!,
                      width: 44,
                      height: 44,
                      cacheWidth: 132,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.broken_image_outlined),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Icon(
                    a.isImage
                        ? Icons.image_outlined
                        : Icons.insert_drive_file_outlined,
                    size: 32,
                  ),
                ),
              Expanded(
                child: CardRow(
                  a.name,
                  '${formatSize(a.size)} · ${store.nameOf(a.byId)}\n${formatDateTime(a.at)}${a.notScanned ? ' · Not virus-scanned' : ''}',
                  onTap: () => _open(context, store, a),
                ),
              ),
              if (canChange)
                IconButton(
                  tooltip: 'Remove ${a.name}',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => _remove(context, store, a),
                ),
            ],
          ),
      ],
    );
  }
}
