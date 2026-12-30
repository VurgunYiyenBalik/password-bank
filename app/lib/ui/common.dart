import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:password_bank_core/password_bank_core.dart';

import '../app/controller.dart';
import '../app/l10n.dart';
import '../app/theme.dart';
import '../platform/files.dart';

/// The app controller, provided above the navigator.
final class ControllerScope extends InheritedNotifier<AppController> {
  const ControllerScope({super.key, required AppController controller, required super.child})
    : super(notifier: controller);

  static AppController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ControllerScope>()!.notifier!;

  /// Without rebuilding when the controller changes.
  static AppController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ControllerScope>()!.notifier!;
}

void showMessage(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

void showError(BuildContext context, Object error) {
  final l = L.of(context);
  // Errors from the operating system (Windows Hello, Keychain, …): show what it said.
  if (error is PlatformException) {
    final details = [
      error.code,
      if (error.message != null && error.message!.isNotEmpty) error.message,
    ];
    showMessage(context, '${l.error(error)} (${details.join(': ')})');
    return;
  }
  // A bug: name it, so it can be reported and found.
  if (errorCodeOf(error) == ErrorCode.unknown) {
    final text = error.toString();
    showMessage(
      context,
      '${l.error(error)} (${text.length > 160 ? '${text.substring(0, 160)}…' : text})',
    );
    return;
  }
  showMessage(context, l.error(error));
}

/// Runs [task] while [setBusy] is true; shows errors as messages. Returns null on error.
Future<T?> runTask<T>(
  BuildContext context,
  void Function(bool busy) setBusy,
  Future<T> Function() task,
) async {
  setBusy(true);
  try {
    return await task();
  } catch (error, stack) {
    if (errorCodeOf(error) == ErrorCode.unknown) debugPrint('Unexpected error: $error\n$stack');
    if (context.mounted) showError(context, error);
    return null;
  } finally {
    if (context.mounted) setBusy(false);
  }
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  bool destructive = false,
}) async {
  final l = L.of(context);
  final result = await showDialog<bool>(
    context: context,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l.cancel)),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  )
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

String formatDateTime(BuildContext context, String? iso) {
  final millis = parseTimestamp(iso);
  if (millis == null) return '—';
  final t = DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
  // "15 Kas 2026 13:30" / "Nov 15, 2026 13:30"
  return DateFormat.yMMMd(L.of(context).languageCode).add_Hm().format(t);
}

/// Password input with a show/hide button. Never offered to the system's autofill or
/// suggestion features.
final class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.autofocus = false,
    this.onSubmitted,
    this.onChanged,
    this.errorText,
    this.enabled = true,
    this.monospace = false,
    this.suffix,
  });

  final TextEditingController controller;
  final String label;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final String? errorText;
  final bool enabled;
  final bool monospace;
  final Widget? suffix;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  var _visible = false;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return TextField(
      controller: widget.controller,
      obscureText: !_visible,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      keyboardType: TextInputType.visiblePassword,
      style: widget.monospace
          ? const TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback)
          : null,
      onSubmitted: widget.onSubmitted,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: widget.errorText,
        errorMaxLines: 3,
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?widget.suffix,
            IconButton(
              tooltip: _visible ? l.hide : l.show,
              icon: Icon(_visible ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              onPressed: () => setState(() => _visible = !_visible),
            ),
          ],
        ),
      ),
    );
  }
}

final class StrengthMeter extends StatelessWidget {
  const StrengthMeter({super.key, required this.result});
  final StrengthResult result;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final color = strengthColors[result.score];
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 0; i < 5; i++)
              Expanded(
                child: Container(
                  height: 5,
                  margin: EdgeInsets.only(right: i < 4 ? 4 : 0),
                  decoration: BoxDecoration(
                    color: i <= result.score ? color : theme.colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '${l.strengthLabel(result.score)} · ~${result.entropyBits} bit',
          style: theme.textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
        ),
        for (final warning in result.warnings)
          Text(
            l.strengthWarning(warning),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
      ],
    );
  }
}

enum NoticeTone { info, warning, danger }

final class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    super.key,
    required this.text,
    this.tone = NoticeTone.warning,
    this.action,
    this.icon,
    this.onClose,
    this.closeTooltip,
  });

  final String text;
  final NoticeTone tone;
  final Widget? action;
  final IconData? icon;

  /// Shows a close button.
  final VoidCallback? onClose;
  final String? closeTooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (tone) {
      NoticeTone.info => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      NoticeTone.warning => (const Color(0xFFFFF4D6), const Color(0xFF7A4B00)),
      NoticeTone.danger => (scheme.errorContainer, scheme.onErrorContainer),
    };
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = tone == NoticeTone.warning && dark ? const Color(0xFF3A2E10) : background;
    final fg = tone == NoticeTone.warning && dark ? const Color(0xFFFFD98A) : foreground;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final iconWidget = Icon(
            icon ?? (tone == NoticeTone.info ? Icons.info_outline : Icons.warning_amber_rounded),
            color: fg,
            size: 20,
          );
          final message = Text(text, style: TextStyle(color: fg));
          final close = onClose == null
              ? null
              : IconButton(
                  tooltip: closeTooltip,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close, size: 18, color: fg),
                  onPressed: onClose,
                );
          // Narrow: the action goes below the text, so the text keeps a readable width.
          if (action != null && constraints.maxWidth < 520) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    iconWidget,
                    const SizedBox(width: 10),
                    Expanded(child: message),
                    ?close,
                  ],
                ),
                Align(alignment: Alignment.centerRight, child: action!),
              ],
            );
          }
          return Row(
            children: [
              iconWidget,
              const SizedBox(width: 10),
              Expanded(child: message),
              if (action != null) ...[const SizedBox(width: 8), action!],
              ?close,
            ],
          );
        },
      ),
    );
  }
}

/// A narrow, centered column for sign-in style screens.
final class NarrowPage extends StatelessWidget {
  const NarrowPage({super.key, required this.children, this.title, this.showBack = false});

  final List<Widget> children;
  final String? title;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: title == null && !showBack
          ? null
          : AppBar(title: title == null ? null : Text(title!), backgroundColor: Colors.transparent),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
            ),
          ),
        ),
      ),
    );
  }
}

final class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 64});
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/logo.png',
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
  );
}

/// Initial-letter avatar with a stable color per title.
final class ItemAvatar extends StatelessWidget {
  const ItemAvatar({super.key, required this.title, this.size = 40});
  final String title;
  final double size;

  @override
  Widget build(BuildContext context) {
    final trimmed = title.trim();
    final letter = trimmed.isEmpty
        ? '?'
        : String.fromCharCodes([trimmed.runes.first]).toUpperCase();
    final hue =
        (trimmed.toLowerCase().codeUnits.fold(0, (sum, unit) => (sum * 31 + unit) & 0xffff) % 360)
            .toDouble();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = HSLColor.fromAHSL(1, hue, 0.55, dark ? 0.35 : 0.45).toColor();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * 0.3)),
      child: Text(
        letter,
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: size * 0.42),
      ),
    );
  }
}

final class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.title, required this.children, this.icon});
  final String title;
  final IconData? icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                ],
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Shows a new recovery key once, with copy / save options, until the user confirms.
final class RecoveryKeyPanel extends StatefulWidget {
  const RecoveryKeyPanel({super.key, required this.recoveryKey, required this.onConfirmed});
  final String recoveryKey;
  final Future<void> Function() onConfirmed;

  @override
  State<RecoveryKeyPanel> createState() => _RecoveryKeyPanelState();
}

class _RecoveryKeyPanelState extends State<RecoveryKeyPanel> {
  var _saved = false;
  var _busy = false;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final controller = ControllerScope.read(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.recoveryKeyBody),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.5)),
          ),
          child: SelectableText(
            widget.recoveryKey,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: monoFont,
              fontFamilyFallback: monoFallback,
              fontSize: 18,
              letterSpacing: 1.2,
              height: 1.6,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.copy, size: 18),
              label: Text(l.copy),
              onPressed: () async {
                await controller.copySecret(widget.recoveryKey);
                if (context.mounted) showMessage(context, l.copied);
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.save_alt, size: 18),
              label: Text(l.saveRecoveryKeyFile),
              onPressed: () async {
                final date = formatDateTime(context, isoTimestamp(DateTime.now()));
                try {
                  await saveTextFile(
                    suggestedName: 'password-bank-recovery-key.txt',
                    content: l.recoveryKeyFileContent(widget.recoveryKey, date),
                    types: textFileTypes,
                  );
                } catch (error) {
                  if (context.mounted) showError(context, error);
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(l.recoveryKeyFileWarning, style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        CheckboxListTile(
          value: _saved,
          onChanged: (value) => setState(() => _saved = value ?? false),
          title: Text(l.recoveryKeySaved),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: !_saved || _busy
              ? null
              : () => runTask(context, (busy) => setState(() => _busy = busy), widget.onConfirmed),
          child: Text(l.continueLabel),
        ),
      ],
    );
  }
}

/// Copies a value with a confirmation message that says when it is cleared again.
Future<void> copyWithMessage(BuildContext context, String value) async {
  final controller = ControllerScope.read(context);
  final l = L.of(context);
  await controller.copySecret(value);
  if (!context.mounted) return;
  final seconds = controller.settings.clipboardClearSeconds;
  showMessage(context, seconds > 0 ? l.copiedClears(seconds) : l.copied);
}

/// Opens only http(s) links without embedded credentials.
Uri? safeWebUri(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed.contains('://') ? trimmed : 'https://$trimmed');
  if (uri == null ||
      !(uri.scheme == 'https' || uri.scheme == 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}

String displayHost(String url) => safeWebUri(url)?.host.replaceFirst(RegExp(r'^www\.'), '') ?? url;
