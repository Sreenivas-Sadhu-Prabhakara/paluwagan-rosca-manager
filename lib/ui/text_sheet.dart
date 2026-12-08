import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

/// Shows a piece of text the app has written — a reminder, a roll call, the
/// ledger statement — and hands it over. **It does not send it.**
///
/// Copy puts the words on the clipboard; Share passes them to the phone's own
/// share sheet. Either way the organiser picks the app, the chat and the
/// moment, and the message goes out under their own name. The app has no
/// messaging permission and no network connection to send it with.
Future<void> showTextSheet(
  BuildContext context, {
  required String title,
  required String text,
  String note =
      'This app will not send anything. Copy or share it, then send it '
      'yourself from Messenger, Viber, WhatsApp or SMS.',
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _TextSheet(title: title, text: text, note: note),
);

class _TextSheet extends StatelessWidget {
  const _TextSheet({
    required this.title,
    required this.text,
    required this.note,
  });

  final String title;
  final String text;
  final String note;

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger?.showSnackBar(
      const SnackBar(content: Text('Copied. Paste it in your chat app.')),
    );
  }

  Future<void> _share(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await SharePlus.instance.share(ShareParams(text: text, subject: title));
    } on Exception {
      // No share sheet on this phone: the clipboard always works.
      await Clipboard.setData(ClipboardData(text: text));
      messenger?.showSnackBar(
        const SnackBar(
          content: Text(
            'This phone has no share sheet. The text was copied instead.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 14),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      text,
                      style: const TextStyle(fontSize: 16, height: 1.4),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                note,
                style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.copy_all_outlined),
                      label: const Text('Copy'),
                      onPressed: () => _copy(context),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share'),
                      onPressed: () => _share(context),
                    ),
                  ),
                ],
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
