import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:password_bank_core/password_bank_core.dart';

import '../app/l10n.dart';
import 'categories.dart';
import 'common.dart';
import 'item_views.dart';
import 'settings.dart';
import 'tools.dart';

export 'item_views.dart' show EditTarget, ItemEditor;

const wideLayout = 900.0;

enum Section { vault, generator, trash, settings }

/// A tab of the vault list: everything, favorites, one entry type or one category.
sealed class VaultTab {
  const VaultTab();
}

final class AllTab extends VaultTab {
  const AllTab();
}

final class FavoritesTab extends VaultTab {
  const FavoritesTab();
}

final class TypeTab extends VaultTab {
  const TypeTab(this.type);
  final String type;
  @override
  bool operator ==(Object other) => other is TypeTab && other.type == type;
  @override
  int get hashCode => type.hashCode;
}

final class CategoryTab extends VaultTab {
  const CategoryTab(this.id);
  final String id;
  @override
  bool operator ==(Object other) => other is CategoryTab && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

bool _inTab(VaultItem item, VaultTab tab) => switch (tab) {
  AllTab() => true,
  FavoritesTab() => item.data.favorite,
  TypeTab(:final type) => item.data.type == type,
  CategoryTab(:final id) => item.data.categoryId == id,
};

final class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  var _section = Section.vault;
  VaultTab _tab = const AllTab();
  String? _selectedId;
  EditTarget? _editing;
  final _searchFocus = FocusNode();

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  bool get _wide => MediaQuery.sizeOf(context).width >= wideLayout;

  Future<void> _newItem() async {
    setState(() => _section = Section.vault);
    // The current tab decides the type or category; otherwise ask.
    final tab = _tab;
    final type = tab is TypeTab ? tab.type : await showTemplateChooser(context);
    if (type == null || !mounted) return;
    final target = EditTarget.create(type: type, categoryId: tab is CategoryTab ? tab.id : null);
    if (_wide) {
      setState(() => _editing = target);
    } else {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => ItemEditorPage(target: target)));
    }
  }

  void _select(String id) {
    if (_wide) {
      setState(() {
        _selectedId = id;
        _editing = null;
      });
    } else {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ItemDetailPage(id: id)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final controller = ControllerScope.of(context);
    final destinations = [
      (Icons.key_outlined, Icons.key, l.vault),
      (Icons.casino_outlined, Icons.casino, l.generator),
      (Icons.delete_outline, Icons.delete, l.trash),
      (Icons.settings_outlined, Icons.settings, l.settings),
    ];
    final list = VaultList(
      tab: _tab,
      onTab: (tab) => setState(() => _tab = tab),
      selectedId: _selectedId,
      searchFocus: _searchFocus,
      onSelect: _select,
      onNew: _newItem,
    );
    final body = switch (_section) {
      Section.vault when _wide => Row(
        children: [
          SizedBox(width: 400, child: list),
          const VerticalDivider(width: 1),
          Expanded(child: _detailPane(l)),
        ],
      ),
      Section.vault => list,
      Section.generator => const GeneratorPage(),
      Section.trash => const TrashPage(),
      Section.settings => const SettingsPage(),
    };

    final content = Column(
      children: [
        if (controller.lockWarning != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: NoticeBanner(
              icon: Icons.timer_outlined,
              text: l.lockWarning(controller.lockWarning!),
              action: TextButton(onPressed: controller.recordActivity, child: Text(l.stayUnlocked)),
            ),
          ),
        Expanded(child: body),
      ],
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyL, control: true): controller.lock,
        const SingleActivator(LogicalKeyboardKey.keyL, meta: true): controller.lock,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _newItem,
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): _newItem,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          setState(() => _section = Section.vault);
          _searchFocus.requestFocus();
        },
      },
      child: Focus(
        autofocus: true,
        child: _wide
            ? Scaffold(
                body: SafeArea(
                  child: Row(
                    children: [
                      NavigationRail(
                        selectedIndex: _section.index,
                        labelType: NavigationRailLabelType.all,
                        onDestinationSelected: (index) =>
                            setState(() => _section = Section.values[index]),
                        leading: const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: AppLogo(size: 40),
                        ),
                        trailing: Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: IconButton(
                                tooltip: '${l.lockNow} (Ctrl+L)',
                                icon: const Icon(Icons.lock_outline),
                                onPressed: controller.lock,
                              ),
                            ),
                          ),
                        ),
                        destinations: [
                          for (final (icon, selected, label) in destinations)
                            NavigationRailDestination(
                              icon: Icon(icon),
                              selectedIcon: Icon(selected),
                              label: Text(label),
                            ),
                        ],
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: content),
                    ],
                  ),
                ),
              )
            : Scaffold(
                body: SafeArea(child: content),
                bottomNavigationBar: NavigationBar(
                  selectedIndex: _section.index,
                  onDestinationSelected: (index) =>
                      setState(() => _section = Section.values[index]),
                  destinations: [
                    for (final (icon, selected, label) in destinations)
                      NavigationDestination(
                        icon: Icon(icon),
                        selectedIcon: Icon(selected),
                        label: label,
                      ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _detailPane(L l) {
    final editing = _editing;
    if (editing != null) {
      return ItemEditor(
        key: ValueKey(editing.id ?? 'new-${editing.type}'),
        target: editing,
        onClosed: (id) => setState(() {
          _editing = null;
          if (id != null) _selectedId = id;
        }),
      );
    }
    final id = _selectedId;
    if (id != null && ControllerScope.of(context).vault.getItem(id) != null) {
      return ItemDetail(
        key: ValueKey(id),
        id: id,
        onEdit: () => setState(() => _editing = EditTarget.edit(id)),
        onRemoved: () => setState(() => _selectedId = null),
      );
    }
    return _Empty(icon: Icons.touch_app_outlined, title: l.selectItem);
  }
}

final class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, this.body, this.action});
  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
            if (body != null) ...[
              const SizedBox(height: 6),
              Text(
                body!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

final class VaultList extends StatefulWidget {
  const VaultList({
    super.key,
    required this.tab,
    required this.onTab,
    required this.selectedId,
    required this.searchFocus,
    required this.onSelect,
    required this.onNew,
  });

  final VaultTab tab;
  final ValueChanged<VaultTab> onTab;
  final String? selectedId;
  final FocusNode searchFocus;
  final ValueChanged<String> onSelect;
  final VoidCallback onNew;

  @override
  State<VaultList> createState() => _VaultListState();
}

class _VaultListState extends State<VaultList> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _categoryMenu(VaultCategory category, Offset position) async {
    final l = L.of(context);
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(position.dx, position.dy, position.dx, position.dy),
      items: [
        PopupMenuItem(value: 'edit', child: Text(l.editCategory)),
        PopupMenuItem(value: 'delete', child: Text(l.deleteCategory)),
      ],
    );
    if (!mounted) return;
    if (choice == 'edit') await showCategoryDialog(context, existing: category);
    if (choice == 'delete' && mounted && await confirmDeleteCategory(context, category)) {
      widget.onTab(const AllTab());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final controller = ControllerScope.of(context);
    final state = controller.state;
    final theme = Theme.of(context);
    final active = activeItems(state.items);
    final categories = state.categories;
    var tab = widget.tab;
    // The tab of a deleted category falls back to "All".
    if (tab case CategoryTab(:final id) when !categories.any((c) => c.id == id)) {
      tab = const AllTab();
    }
    final current = tab;
    final types = [
      for (final type in ItemTypes.all)
        if (active.any((i) => i.data.type == type)) type,
    ];
    final visible = sortItems(
      searchItems(active.where((i) => _inTab(i, current)), _query.text),
      l.languageCode,
    );
    final categoriesById = {for (final c in categories) c.id: c};
    final reminder = exportReminder(state);

    int count(VaultTab t) => active.where((i) => _inTab(i, t)).length;

    Widget chip(
      VaultTab value,
      String label, {
      IconData? icon,
      Color? color,
      VaultCategory? category,
    }) {
      final choice = ChoiceChip(
        selected: current == value,
        showCheckmark: false,
        avatar: color != null
            ? CircleAvatar(radius: 6, backgroundColor: color)
            : (icon == null ? null : Icon(icon, size: 16)),
        label: Text('$label (${count(value)})'),
        onSelected: (_) => widget.onTab(value),
      );
      if (category == null) return choice;
      return GestureDetector(
        onSecondaryTapDown: (details) => _categoryMenu(category, details.globalPosition),
        onLongPressStart: (details) => _categoryMenu(category, details.globalPosition),
        child: choice,
      );
    }

    Widget listBody;
    if (active.isEmpty) {
      listBody = _Empty(
        icon: Icons.key_outlined,
        title: l.emptyVaultTitle,
        body: l.emptyVaultBody,
        action: FilledButton.icon(
          onPressed: widget.onNew,
          icon: const Icon(Icons.add),
          label: Text(l.addItem),
        ),
      );
    } else if (visible.isEmpty) {
      listBody = _query.text.trim().isNotEmpty
          ? _Empty(icon: Icons.search_off, title: l.noResults(_query.text.trim()))
          : current is FavoritesTab
          ? _Empty(icon: Icons.star_outline, title: l.noFavorites)
          : _Empty(icon: Icons.inbox_outlined, title: l.emptyTab);
    } else {
      listBody = ListView.builder(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
        itemCount: visible.length,
        itemBuilder: (context, index) {
          final item = visible[index];
          final subtitle = entrySubtitle(item.data);
          final category = current is CategoryTab ? null : categoriesById[item.data.categoryId];
          return ListTile(
            selected: item.id == widget.selectedId,
            selectedTileColor: theme.colorScheme.secondaryContainer,
            leading: EntryAvatar(data: item.data),
            title: Text(item.data.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: subtitle.isEmpty && category == null
                ? null
                : Row(
                    children: [
                      if (category != null) ...[
                        CircleAvatar(radius: 4, backgroundColor: categoryColor(context, category)),
                        const SizedBox(width: 6),
                        Flexible(
                          flex: 0,
                          child: Text(category.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        if (subtitle.isNotEmpty) const Text(' · '),
                      ],
                      Expanded(child: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ],
                  ),
            trailing: item.data.favorite
                ? const Icon(Icons.star_rounded, color: Color(0xFFE0A100))
                : null,
            onTap: () => widget.onSelect(item.id),
          );
        },
      );
    }

    final chips = <Widget>[
      chip(const AllTab(), l.allItems),
      chip(const FavoritesTab(), l.favorites, icon: Icons.star_rounded),
      // Type tabs once there is more than plain accounts.
      if (types.length > 1 || (types.isNotEmpty && types.single != ItemTypes.login))
        for (final type in types) chip(TypeTab(type), l.typeTab(type), icon: typeIcon(type)),
      for (final category in categories)
        chip(
          CategoryTab(category.id),
          category.name,
          color: categoryColor(context, category),
          category: category,
        ),
      ActionChip(
        avatar: const Icon(Icons.add, size: 16),
        label: Text(l.newCategory),
        onPressed: () async {
          final created = await showCategoryDialog(context);
          if (created != null) widget.onTab(CategoryTab(created.id));
        },
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.vault,
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(l.itemCount(active.length), style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: widget.onNew,
                icon: const Icon(Icons.add, size: 18),
                label: Text(l.addItem),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _query,
            focusNode: widget.searchFocus,
            onChanged: (_) => setState(() {}),
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: l.searchHint,
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(_query.clear),
                    ),
            ),
          ),
        ),
        // Wraps onto more lines instead of scrolling sideways (a mouse can't drag-scroll).
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Wrap(spacing: 8, runSpacing: 6, children: chips),
        ),
        if (!state.recoveryKeyConfirmed && controller.pendingRecoveryKey == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: NoticeBanner(
              tone: NoticeTone.danger,
              text: l.recoveryKeyUnconfirmed,
              action: TextButton(
                onPressed: () => showRotateRecoveryKeyDialog(context),
                child: Text(l.createNewRecoveryKey),
              ),
            ),
          ),
        if (reminder != ExportReminder.none &&
            controller.prefs.exportReminders &&
            controller.prefs.reminderHiddenFor != (state.modifiedAt ?? ''))
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: NoticeBanner(
              closeTooltip: l.hideUntilNextChange,
              onClose: () => controller.updatePrefs(
                (p) => p.copyWith(reminderHiddenFor: () => state.modifiedAt ?? ''),
              ),
              text: reminder == ExportReminder.neverExported
                  ? l.neverExported
                  : l.unexportedChanges,
              action: TextButton(
                onPressed: () async {
                  try {
                    if (await controller.exportVaultFile() && context.mounted) {
                      showMessage(context, l.exported);
                    }
                  } catch (error) {
                    if (context.mounted) showError(context, error);
                  }
                },
                child: Text(l.exportNow),
              ),
            ),
          ),
        const SizedBox(height: 4),
        Expanded(child: listBody),
      ],
    );
  }
}
