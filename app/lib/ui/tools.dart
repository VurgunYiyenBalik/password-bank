import 'package:flutter/material.dart';
import 'package:password_bank_core/password_bank_core.dart';

import '../app/l10n.dart';
import '../app/theme.dart';
import 'common.dart';

/// Generator with its options; the options are saved in the vault (and travel with the file).
final class GeneratorPanel extends StatefulWidget {
  const GeneratorPanel({super.key, this.onUse});
  final ValueChanged<String>? onUse;

  @override
  State<GeneratorPanel> createState() => _GeneratorPanelState();
}

class _GeneratorPanelState extends State<GeneratorPanel> {
  late GeneratorOptions _options;
  late String _password;

  @override
  void initState() {
    super.initState();
    _options = ControllerScope.read(context).settings.generator;
    _password = generatePassword(_options);
  }

  void _change(GeneratorOptions options, {bool persist = true}) {
    setState(() {
      _options = options;
      _password = generatePassword(options);
    });
    if (persist) {
      final vault = ControllerScope.read(context).vault;
      vault.updateSettings((s) => s.copyWith(generator: options)).catchError((Object error) {
        if (mounted) showError(context, error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final theme = Theme.of(context);
    Widget option(String label, bool value, GeneratorOptions Function(bool) update) =>
        CheckboxListTile(
          value: value,
          onChanged: (checked) => _change(update(checked ?? false)),
          title: Text(label),
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: SelectableText(
            _password,
            style: const TextStyle(
              fontFamily: monoFont,
              fontFamilyFallback: monoFallback,
              fontSize: 20,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: 10),
        StrengthMeter(result: estimatePasswordStrength(_password)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => setState(() => _password = generatePassword(_options)),
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(l.regenerate),
            ),
            OutlinedButton.icon(
              onPressed: () => copyWithMessage(context, _password),
              icon: const Icon(Icons.copy, size: 18),
              label: Text(l.copy),
            ),
            if (widget.onUse != null)
              FilledButton.icon(
                onPressed: () => widget.onUse!(_password),
                icon: const Icon(Icons.check, size: 18),
                label: Text(l.usePassword),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text('${l.length}: ${_options.length}', style: theme.textTheme.titleSmall),
            Expanded(
              child: Slider(
                min: GeneratorOptions.minLength.toDouble(),
                max: 64,
                divisions: 60,
                value: _options.length.clamp(GeneratorOptions.minLength, 64).toDouble(),
                onChanged: (value) =>
                    _change(_options.copyWith(length: value.round()), persist: false),
                onChangeEnd: (value) => _change(_options.copyWith(length: value.round())),
              ),
            ),
          ],
        ),
        option(l.lowercase, _options.lowercase, (v) => _options.copyWith(lowercase: v)),
        option(l.uppercase, _options.uppercase, (v) => _options.copyWith(uppercase: v)),
        option(l.digits, _options.digits, (v) => _options.copyWith(digits: v)),
        option(l.symbols, _options.symbols, (v) => _options.copyWith(symbols: v)),
        option(
          l.excludeAmbiguous,
          _options.excludeAmbiguous,
          (v) => _options.copyWith(excludeAmbiguous: v),
        ),
      ],
    );
  }
}

final class GeneratorPage extends StatelessWidget {
  const GeneratorPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          l.generator,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: const GeneratorPanel(),
          ),
        ),
      ],
    );
  }
}

Future<String?> showGeneratorDialog(BuildContext context) {
  final l = L.of(context);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l.generator),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: GeneratorPanel(onUse: (password) => Navigator.pop(context, password)),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel))],
    ),
  );
}

final class TrashPage extends StatelessWidget {
  const TrashPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final controller = ControllerScope.of(context);
    final theme = Theme.of(context);
    final trashed = trashedItems(controller.state.items);

    Future<void> act(Future<void> Function() action, String done) async {
      try {
        await action();
        if (context.mounted) showMessage(context, done);
      } catch (error) {
        if (context.mounted) showError(context, error);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l.trash,
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (trashed.isNotEmpty)
                OutlinedButton.icon(
                  icon: const Icon(Icons.delete_forever_outlined, size: 18),
                  label: Text(l.emptyTrash),
                  onPressed: () async {
                    if (await confirm(
                      context,
                      title: l.emptyTrash,
                      body: l.emptyTrashBody(trashed.length),
                      action: l.deleteForever,
                      destructive: true,
                    )) {
                      await act(() => controller.vault.emptyTrash(), l.emptyTrash);
                    }
                  },
                ),
            ],
          ),
        ),
        Expanded(
          child: trashed.isEmpty
              ? Center(child: Text(l.trashEmpty, style: theme.textTheme.titleMedium))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: trashed.length,
                  itemBuilder: (context, index) {
                    final item = trashed[index];
                    return ListTile(
                      leading: ItemAvatar(title: item.data.title),
                      title: Text(item.data.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(l.deletedAt(formatDateTime(context, item.deletedAt))),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: l.restore,
                            icon: const Icon(Icons.restore),
                            onPressed: () =>
                                act(() => controller.vault.restoreItem(item.id), l.restored),
                          ),
                          IconButton(
                            tooltip: l.deleteForever,
                            icon: const Icon(Icons.delete_forever_outlined),
                            onPressed: () async {
                              if (await confirm(
                                context,
                                title: l.deleteForever,
                                body: l.deleteForeverBody(item.data.title),
                                action: l.deleteForever,
                                destructive: true,
                              )) {
                                await act(
                                  () => controller.vault.purgeItem(item.id),
                                  l.deleteForever,
                                );
                              }
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
