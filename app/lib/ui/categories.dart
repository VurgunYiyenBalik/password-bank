import 'package:flutter/material.dart';
import 'package:password_bank_core/password_bank_core.dart';

import '../app/l10n.dart';
import '../app/theme.dart';
import 'color_picker.dart';
import 'common.dart';

/// A round color button; without a color it shows a palette icon (custom color).
final class ColorSwatchButton extends StatelessWidget {
  const ColorSwatchButton({
    super.key,
    required this.color,
    required this.selected,
    required this.onTap,
    this.tooltip,
  });

  final String? color;
  final bool selected;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = color == null ? null : parseHexColor(color!);
    final button = InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          gradient: fill == null
              ? const SweepGradient(
                  colors: [
                    Colors.red,
                    Colors.yellow,
                    Colors.green,
                    Colors.cyan,
                    Colors.blue,
                    Colors.purple,
                    Colors.red,
                  ],
                )
              : null,
          border: selected
              ? Border.all(color: scheme.onSurface, width: 3)
              : Border.all(color: scheme.outlineVariant),
        ),
        child: fill == null ? const Icon(Icons.colorize, size: 16, color: Colors.white) : null,
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

/// The category's color, or the theme's secondary color.
Color categoryColor(BuildContext context, VaultCategory category) => category.color == null
    ? Theme.of(context).colorScheme.secondary
    : parseHexColor(category.color!);

/// Creates a category or edits [existing]. Returns the category, or null when cancelled.
Future<VaultCategory?> showCategoryDialog(BuildContext context, {VaultCategory? existing}) =>
    showDialog<VaultCategory>(
      context: context,
      builder: (_) => _CategoryDialog(existing: existing),
    );

final class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({this.existing});
  final VaultCategory? existing;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late String? _color = widget.existing?.color;
  var _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _busy) return;
    final vault = ControllerScope.read(context).vault;
    final existing = widget.existing;
    final saved = await runTask(
      context,
      (busy) => setState(() => _busy = busy),
      () => existing == null
          ? vault.createCategory(_name.text, color: _color)
          : vault.updateCategory(existing.id, name: _name.text, color: _color),
    );
    if (saved != null && mounted) Navigator.pop(context, saved);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final custom = _color != null && !accentPresets.contains(_color);
    return AlertDialog(
      title: Text(widget.existing == null ? l.newCategory : l.editCategory),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              maxLength: VaultCategory.maxName,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                labelText: l.categoryName,
                hintText: l.tr ? 'Sosyal' : 'Social',
              ),
            ),
            const SizedBox(height: 8),
            Text(l.categoryColor, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Tooltip(
                  message: l.defaultColor,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _color = null),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.onSurface,
                          width: _color == null ? 3 : 1,
                        ),
                      ),
                      child: const Icon(Icons.block, size: 16),
                    ),
                  ),
                ),
                for (final hex in accentPresets)
                  ColorSwatchButton(
                    color: hex,
                    selected: _color == hex,
                    onTap: () => setState(() => _color = hex),
                  ),
                ColorSwatchButton(
                  color: custom ? _color : null,
                  selected: custom,
                  tooltip: l.customColor,
                  onTap: () async {
                    final picked = await showColorPickerDialog(
                      context,
                      initial: _color ?? defaultAccent,
                    );
                    if (picked != null) setState(() => _color = picked);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(
          onPressed: _busy || _name.text.trim().isEmpty ? null : _save,
          child: Text(l.save),
        ),
      ],
    );
  }
}

Future<bool> confirmDeleteCategory(BuildContext context, VaultCategory category) async {
  final l = L.of(context);
  final vault = ControllerScope.read(context).vault;
  final ok = await confirm(
    context,
    title: l.deleteCategory,
    body: l.deleteCategoryBody(category.name),
    action: l.delete,
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  return await runTask(context, (_) {}, () async {
        await vault.deleteCategory(category.id);
        return true;
      }) ??
      false;
}

/// Settings: list, add, edit and delete categories.
final class CategoriesSection extends StatelessWidget {
  const CategoriesSection({super.key});

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final state = ControllerScope.of(context).state;
    final theme = Theme.of(context);
    return SectionCard(
      title: l.categories,
      icon: Icons.label_outline,
      children: [
        Text(l.categoriesHint, style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        if (state.categories.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(l.noCategoriesYet))
        else
          for (final category in state.categories)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(radius: 8, backgroundColor: categoryColor(context, category)),
              title: Text(category.name),
              subtitle: Text(
                l.itemCount(
                  state.items.where((i) => !i.isTrashed && i.data.categoryId == category.id).length,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: l.editCategory,
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => showCategoryDialog(context, existing: category),
                  ),
                  IconButton(
                    tooltip: l.deleteCategory,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => confirmDeleteCategory(context, category),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => showCategoryDialog(context),
            icon: const Icon(Icons.add, size: 18),
            label: Text(l.newCategory),
          ),
        ),
      ],
    );
  }
}
