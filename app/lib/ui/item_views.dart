import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:password_bank_core/password_bank_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/l10n.dart';
import '../app/theme.dart';
import 'categories.dart';
import 'common.dart';
import 'tools.dart';

IconData typeIcon(String type) => switch (type) {
  ItemTypes.login => Icons.person_outline,
  ItemTypes.license => Icons.vpn_key_outlined,
  ItemTypes.card => Icons.credit_card,
  ItemTypes.wifi => Icons.wifi,
  ItemTypes.note => Icons.sticky_note_2_outlined,
  _ => Icons.description_outlined,
};

/// Avatar for a list entry: the first letter for accounts, an icon for the other types.
final class EntryAvatar extends StatelessWidget {
  const EntryAvatar({super.key, required this.data, this.size = 40});
  final VaultItemData data;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (data.type == ItemTypes.login) return ItemAvatar(title: data.title, size: size);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(typeIcon(data.type), color: scheme.onTertiaryContainer, size: size * 0.55),
    );
  }
}

String _lastDigits(String number) {
  final digits = number.replaceAll(RegExp(r'\D'), '');
  return digits.length <= 4 ? digits : digits.substring(digits.length - 4);
}

/// The second line of a list entry (never a secret).
String entrySubtitle(VaultItemData data) => switch (data.type) {
  ItemTypes.login => data.username.isNotEmpty ? data.username : displayHost(data.url),
  ItemTypes.license => [
    data.field('licensedTo'),
    data.field('version'),
  ].where((s) => s.isNotEmpty).join(' · '),
  ItemTypes.card => [
    data.field('bank'),
    if (data.field('number').isNotEmpty) '•••• ${_lastDigits(data.field('number'))}',
  ].where((s) => s.isNotEmpty).join(' · '),
  ItemTypes.wifi => data.field('ssid'),
  _ => '',
};

/// Asks which kind of entry to create.
Future<String?> showTemplateChooser(BuildContext context) {
  final l = L.of(context);
  return showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(l.chooseTemplate),
      children: [
        for (final type in ItemTypes.all)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, type),
            child: ListTile(
              leading: Icon(typeIcon(type)),
              title: Text(l.typeLabel(type)),
              subtitle: Text(l.typeHint(type)),
            ),
          ),
      ],
    ),
  );
}

// ---- detail -------------------------------------------------------------------------------

final class ItemDetailPage extends StatelessWidget {
  const ItemDetailPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: ItemDetail(
        id: id,
        onEdit: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => ItemEditorPage(target: EditTarget.edit(id))),
        ),
        onRemoved: () => Navigator.of(context).maybePop(),
      ),
    );
  }
}

final class ItemDetail extends StatelessWidget {
  const ItemDetail({super.key, required this.id, required this.onEdit, required this.onRemoved});
  final String id;
  final VoidCallback onEdit;
  final VoidCallback onRemoved;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final controller = ControllerScope.of(context);
    final item = controller.vault.getItem(id);
    final theme = Theme.of(context);
    if (item == null || item.isTrashed) {
      return Center(child: Text(l.itemGone, textAlign: TextAlign.center));
    }
    final data = item.data;
    final template = data.template;
    final category = controller.state.categories.where((c) => c.id == data.categoryId).firstOrNull;
    final rows = <Widget>[
      for (final spec in template.fields)
        if (data.field(spec.key).isNotEmpty) _fieldRow(context, data, spec),
      // Values of fields the template doesn't know (e.g. after a type change) are still shown.
      for (final MapEntry(:key, :value) in data.fields.entries)
        if (template.spec(key) == null) _FieldRow(label: key, value: value),
    ];

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            EntryAvatar(data: data, size: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    data.title,
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _Tag(icon: typeIcon(data.type), label: l.typeLabel(data.type)),
                      if (category != null)
                        _Tag(
                          icon: Icons.label,
                          label: category.name,
                          color: categoryColor(context, category),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: l.favorite,
              icon: Icon(
                data.favorite ? Icons.star_rounded : Icons.star_outline_rounded,
                color: data.favorite ? const Color(0xFFE0A100) : null,
              ),
              onPressed: () =>
                  controller.vault.setFavorite(id, !data.favorite).catchError((Object e) {
                    if (context.mounted) showError(context, e);
                    return item;
                  }),
            ),
            IconButton(tooltip: l.edit, icon: const Icon(Icons.edit_outlined), onPressed: onEdit),
            IconButton(
              tooltip: l.moveToTrash,
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                try {
                  await controller.vault.trashItem(id);
                  onRemoved();
                  if (context.mounted) showMessage(context, l.movedToTrash);
                } catch (error) {
                  if (context.mounted) showError(context, error);
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (rows.isNotEmpty) Card(child: Column(children: rows)),
        if (data.notes.isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.notes, style: theme.textTheme.labelLarge),
                  const SizedBox(height: 6),
                  SelectableText(data.notes),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Text(
          '${l.created}: ${formatDateTime(context, item.createdAt)}',
          style: theme.textTheme.bodySmall,
        ),
        Text(
          '${l.modified}: ${formatDateTime(context, item.updatedAt)}',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _fieldRow(BuildContext context, VaultItemData data, FieldSpec spec) {
    final l = L.of(context);
    final value = data.field(spec.key);
    final label = l.fieldLabel(data.type, spec.key);
    switch (spec.kind) {
      case FieldKind.totp:
        return _TotpRow(label: label, secret: value);
      case FieldKind.url:
        return _FieldRow(
          label: label,
          value: value,
          extra: IconButton(
            tooltip: l.openWebsite,
            icon: const Icon(Icons.open_in_new),
            onPressed: () async {
              final web = safeWebUri(value);
              if (web == null) {
                showMessage(context, l.unsafeLink);
                return;
              }
              await launchUrl(web, mode: LaunchMode.externalApplication);
            },
          ),
        );
      case FieldKind.cardNumber:
        return _FieldRow(
          label: label,
          value: value,
          secret: true,
          masked: '•••• •••• •••• ${_lastDigits(value)}',
          display: value
              .replaceAll(RegExp(r'\s'), '')
              .replaceAllMapped(RegExp(r'.{4}(?!$)'), (m) => '${m[0]} '),
          copyValue: value.replaceAll(RegExp(r'\s'), ''),
        );
      case FieldKind.secret:
        return _FieldRow(label: label, value: value, secret: true);
      case FieldKind.text || FieldKind.email || FieldKind.date:
        return _FieldRow(label: label, value: value);
    }
  }
}

final class _Tag extends StatelessWidget {
  const _Tag({required this.icon, required this.label, this.color});
  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = color ?? scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: tint),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: color == null ? null : tint),
          ),
        ],
      ),
    );
  }
}

final class _FieldRow extends StatefulWidget {
  const _FieldRow({
    required this.label,
    required this.value,
    this.secret = false,
    this.extra,
    this.masked,
    this.display,
    this.copyValue,
  });

  final String label;
  final String value;
  final bool secret;
  final Widget? extra;

  /// Shown instead of dots while hidden.
  final String? masked;

  /// Shown when revealed (defaults to the value).
  final String? display;
  final String? copyValue;

  @override
  State<_FieldRow> createState() => _FieldRowState();
}

class _FieldRowState extends State<_FieldRow> {
  var _revealed = false;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final theme = Theme.of(context);
    final hidden = widget.secret && !_revealed;
    return ListTile(
      title: Text(widget.label, style: theme.textTheme.labelMedium),
      subtitle: hidden
          ? Text(
              widget.masked ?? '••••••••••••',
              style: const TextStyle(fontSize: 18, letterSpacing: 2),
            )
          : SelectableText(
              widget.display ?? widget.value,
              style: widget.secret
                  ? const TextStyle(
                      fontFamily: monoFont,
                      fontFamilyFallback: monoFallback,
                      fontSize: 16,
                    )
                  : null,
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.secret)
            IconButton(
              tooltip: hidden ? l.show : l.hide,
              icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _revealed = !_revealed),
            ),
          ?widget.extra,
          IconButton(
            tooltip: l.copy,
            icon: const Icon(Icons.copy),
            onPressed: () => copyWithMessage(context, widget.copyValue ?? widget.value),
          ),
        ],
      ),
    );
  }
}

final class _TotpRow extends StatefulWidget {
  const _TotpRow({required this.label, required this.secret});
  final String label;
  final String secret;

  @override
  State<_TotpRow> createState() => _TotpRowState();
}

class _TotpRowState extends State<_TotpRow> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final theme = Theme.of(context);
    TotpCode? code;
    try {
      code = generateTotp(parseTotp(widget.secret));
    } on PasswordBankException {
      code = null;
    }
    if (code == null) {
      return ListTile(
        title: Text(widget.label, style: theme.textTheme.labelMedium),
        subtitle: Text(l.totpInvalid),
      );
    }
    final current = code;
    return ListTile(
      title: Text(widget.label, style: theme.textTheme.labelMedium),
      subtitle: Text(
        formatTotpCode(current.code),
        // The selected typeface with fixed-width digits, so the code doesn't jump.
        style: const TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: 3,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 30,
            height: 30,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: current.remainingSeconds / current.period,
                  strokeWidth: 3,
                ),
                Text('${current.remainingSeconds}', style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: l.copy,
            icon: const Icon(Icons.copy),
            onPressed: () => copyWithMessage(context, current.code),
          ),
        ],
      ),
    );
  }
}

// ---- editor -----------------------------------------------------------------------------------

/// Target of the editor: a new entry (of a type, maybe in a category) or an existing one.
final class EditTarget {
  const EditTarget.create({this.type = ItemTypes.login, this.categoryId}) : id = null;
  const EditTarget.edit(String this.id) : type = null, categoryId = null;
  final String? id;
  final String? type;
  final String? categoryId;
}

final class ItemEditorPage extends StatelessWidget {
  const ItemEditorPage({super.key, required this.target});
  final EditTarget target;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ItemEditor(target: target, onClosed: (_) => Navigator.of(context).pop()),
      ),
    );
  }
}

final class ItemEditor extends StatefulWidget {
  const ItemEditor({super.key, required this.target, required this.onClosed});
  final EditTarget target;

  /// Called with the saved entry's id, or null when cancelled.
  final ValueChanged<String?> onClosed;

  @override
  State<ItemEditor> createState() => _ItemEditorState();
}

class _ItemEditorState extends State<ItemEditor> {
  late final VaultItemData _initial;
  late String _type;
  late final _title = TextEditingController(text: _initial.title);
  late final _notes = TextEditingController(text: _initial.notes);
  final _fields = <String, TextEditingController>{};
  late bool _favorite;
  String? _categoryId;
  var _busy = false;
  var _submitted = false;
  var _categoryResets = 0;

  @override
  void initState() {
    super.initState();
    final target = widget.target;
    final id = target.id;
    _initial =
        (id == null ? null : ControllerScope.read(context).vault.getItem(id)?.data) ??
        VaultItemData(type: target.type ?? ItemTypes.login, categoryId: target.categoryId);
    _type = _initial.type;
    _favorite = _initial.favorite;
    _categoryId = _initial.categoryId;
    for (final MapEntry(:key, :value) in _initial.fields.entries) {
      _fields[key] = TextEditingController(text: value);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _field(String key) => _fields.putIfAbsent(key, TextEditingController.new);

  ItemTemplate get _template => ItemTemplate.of(_type, _initial.fields);

  VaultItemData get _data {
    final template = _template;
    return VaultItemData(
      type: _type,
      title: _title.text,
      notes: _notes.text,
      favorite: _favorite,
      categoryId: _categoryId,
      fields: {
        for (final MapEntry(:key, :value) in _fields.entries)
          // Values of fields the chosen type doesn't have are not kept.
          if (template.spec(key) != null && value.text.isNotEmpty) key: value.text,
      },
    );
  }

  bool get _dirty {
    final data = _data;
    // An untouched new entry is not a change (it doesn't validate: its title is empty).
    if (data == _initial) return false;
    try {
      return data.validated() != _initial;
    } on PasswordBankException {
      return true;
    }
  }

  Future<void> _cancel() async {
    if (!_dirty) {
      widget.onClosed(null);
      return;
    }
    final l = L.of(context);
    final discard = await confirm(
      context,
      title: l.discardTitle,
      body: l.discardBody,
      action: l.discard,
      destructive: true,
    );
    if (discard) widget.onClosed(null);
  }

  bool get _totpInvalid {
    final totp = _fields['totp']?.text.trim() ?? '';
    return _template.spec('totp') != null && totp.isNotEmpty && !isValidTotp(totp);
  }

  Future<void> _save() async {
    setState(() => _submitted = true);
    final data = _data;
    if (data.title.trim().isEmpty || _totpInvalid) return;
    final vault = ControllerScope.read(context).vault;
    final l = L.of(context);
    final id = widget.target.id;
    final saved = await runTask(
      context,
      (busy) => setState(() => _busy = busy),
      () => id == null ? vault.createItem(data) : vault.updateItem(id, data),
    );
    if (saved != null && mounted) {
      showMessage(context, l.saved);
      widget.onClosed(saved.id);
    }
  }

  Widget _input(FieldSpec spec) {
    final l = L.of(context);
    final controller = _field(spec.key);
    final label = l.fieldLabel(_type, spec.key);
    switch (spec.kind) {
      case FieldKind.secret || FieldKind.cardNumber:
        final isPassword = spec.key == 'password';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PasswordField(
              controller: controller,
              label: label,
              monospace: true,
              onChanged: (_) => setState(() {}),
              suffix: isPassword
                  ? IconButton(
                      tooltip: l.generate,
                      icon: const Icon(Icons.casino_outlined),
                      onPressed: () async {
                        final generated = await showGeneratorDialog(context);
                        if (generated != null) setState(() => controller.text = generated);
                      },
                    )
                  : null,
            ),
            if (isPassword && controller.text.isNotEmpty) ...[
              const SizedBox(height: 8),
              StrengthMeter(result: estimatePasswordStrength(controller.text)),
            ],
          ],
        );
      case FieldKind.totp:
        return TextField(
          controller: controller,
          maxLength: spec.maxLength,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(fontFamily: monoFont, fontFamilyFallback: monoFallback),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: label,
            hintText: l.totpHint,
            errorText: _totpInvalid ? l.totpInvalid : null,
            counterText: '',
          ),
        );
      case FieldKind.text || FieldKind.url || FieldKind.email || FieldKind.date:
        return TextField(
          controller: controller,
          maxLength: spec.maxLength,
          autocorrect: false,
          enableSuggestions: spec.kind == FieldKind.text,
          keyboardType: switch (spec.kind) {
            FieldKind.url => TextInputType.url,
            FieldKind.email => TextInputType.emailAddress,
            FieldKind.date => TextInputType.datetime,
            _ => TextInputType.text,
          },
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: label,
            hintText: switch (spec.kind) {
              FieldKind.url => 'https://',
              FieldKind.date => l.tr ? 'GG.AA.YYYY' : 'YYYY-MM-DD',
              _ => null,
            },
            counterText: '',
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final theme = Theme.of(context);
    final categories = ControllerScope.of(context).state.categories;
    final titleError = _submitted && _title.text.trim().isEmpty ? l.titleRequired : null;
    final knownType = ItemTypes.all.contains(_type);
    // A category deleted elsewhere is shown as "no category".
    final categoryValue = categories.any((c) => c.id == _categoryId) ? _categoryId : null;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
          const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
          const SingleActivator(LogicalKeyboardKey.escape): _cancel,
        },
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.target.id == null ? l.newItemTitle : l.editItemTitle,
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(onPressed: _busy ? null : _cancel, child: Text(l.cancel)),
                const SizedBox(width: 8),
                FilledButton(onPressed: _busy ? null : _save, child: Text(l.save)),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                if (knownType)
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _type,
                      decoration: InputDecoration(labelText: l.entryType),
                      items: [
                        for (final type in ItemTypes.all)
                          DropdownMenuItem(
                            value: type,
                            child: Row(
                              children: [
                                Icon(typeIcon(type), size: 18),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(l.typeLabel(type), overflow: TextOverflow.ellipsis),
                                ),
                              ],
                            ),
                          ),
                      ],
                      onChanged: (type) {
                        if (type != null) setState(() => _type = type);
                      },
                    ),
                  ),
                SizedBox(
                  width: 240,
                  child: DropdownButtonFormField<String?>(
                    isExpanded: true,
                    key: ValueKey(Object.hash(categories.length, _categoryId, _categoryResets)),
                    initialValue: categoryValue,
                    decoration: InputDecoration(labelText: l.category),
                    items: [
                      DropdownMenuItem(value: null, child: Text(l.noCategory)),
                      for (final category in categories)
                        DropdownMenuItem(
                          value: category.id,
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 6,
                                backgroundColor: categoryColor(context, category),
                              ),
                              const SizedBox(width: 8),
                              Flexible(child: Text(category.name, overflow: TextOverflow.ellipsis)),
                            ],
                          ),
                        ),
                      DropdownMenuItem(value: '+', child: Text('+ ${l.newCategory}')),
                    ],
                    onChanged: (value) async {
                      if (value == '+') {
                        final created = await showCategoryDialog(context);
                        setState(() {
                          _categoryId = created?.id ?? _categoryId;
                          _categoryResets++;
                        });
                        return;
                      }
                      setState(() => _categoryId = value);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _title,
              autofocus: widget.target.id == null,
              maxLength: ItemLimits.title,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: l.title,
                errorText: titleError,
                counterText: '',
              ),
            ),
            for (final spec in _template.fields) ...[const SizedBox(height: 14), _input(spec)],
            const SizedBox(height: 14),
            TextField(
              controller: _notes,
              maxLength: ItemLimits.notes,
              minLines: _type == ItemTypes.note ? 8 : 3,
              maxLines: 20,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: l.notes, alignLabelWithHint: true),
            ),
            SwitchListTile(
              value: _favorite,
              onChanged: (value) => setState(() => _favorite = value),
              title: Text(l.favorite),
              contentPadding: EdgeInsets.zero,
            ),
          ],
        ),
      ),
    );
  }
}
