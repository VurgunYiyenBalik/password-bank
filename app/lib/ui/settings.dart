import 'dart:io';

import 'package:flutter/material.dart';
import 'package:password_bank_core/password_bank_core.dart';

import '../app/l10n.dart';
import '../app/theme.dart';
import '../platform/device_prefs.dart';
import '../platform/files.dart';
import 'auth.dart';
import 'categories.dart';
import 'color_picker.dart';
import 'common.dart';

final class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          l.settings,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _AppearanceSection(),
                SizedBox(height: 16),
                CategoriesSection(),
                SizedBox(height: 16),
                _SecuritySection(),
                SizedBox(height: 16),
                _DataSection(),
                SizedBox(height: 16),
                _DangerSection(),
                SizedBox(height: 16),
                _AboutSection(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> _updateSettings(
  BuildContext context,
  VaultSettings Function(VaultSettings) change,
) async {
  try {
    await ControllerScope.read(context).vault.updateSettings(change);
  } catch (error) {
    if (context.mounted) showError(context, error);
  }
}

final class _Row extends StatelessWidget {
  const _Row({required this.title, this.subtitle, required this.child});
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 8,
        spacing: 16,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

final class _AppearanceSection extends StatelessWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final settings = ControllerScope.of(context).settings;
    return SectionCard(
      title: l.appearance,
      icon: Icons.palette_outlined,
      children: [
        _Row(
          title: l.theme,
          child: SegmentedButton<AppTheme>(
            segments: [
              ButtonSegment(value: AppTheme.system, label: Text(l.themeSystem)),
              ButtonSegment(value: AppTheme.light, label: Text(l.themeLight)),
              ButtonSegment(value: AppTheme.dark, label: Text(l.themeDark)),
            ],
            selected: {settings.theme},
            onSelectionChanged: (value) =>
                _updateSettings(context, (s) => s.copyWith(theme: value.first)),
          ),
        ),
        _Row(
          title: l.accentColor,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final hex in accentPresets)
                ColorSwatchButton(
                  color: hex,
                  selected: settings.accent == hex,
                  onTap: () => _updateSettings(context, (s) => s.copyWith(accent: hex)),
                ),
              ColorSwatchButton(
                color: accentPresets.contains(settings.accent) ? null : settings.accent,
                selected: !accentPresets.contains(settings.accent),
                tooltip: l.customColor,
                onTap: () async {
                  final picked = await showColorPickerDialog(context, initial: settings.accent);
                  if (picked != null && context.mounted) {
                    await _updateSettings(context, (s) => s.copyWith(accent: picked));
                  }
                },
              ),
            ],
          ),
        ),
        _Row(
          title: l.language,
          child: DropdownButton<AppLanguage>(
            value: settings.language,
            items: [
              DropdownMenuItem(value: AppLanguage.system, child: Text(l.languageSystem)),
              const DropdownMenuItem(value: AppLanguage.tr, child: Text('Türkçe')),
              const DropdownMenuItem(value: AppLanguage.en, child: Text('English')),
            ],
            onChanged: (value) {
              if (value != null) _updateSettings(context, (s) => s.copyWith(language: value));
            },
          ),
        ),
        _Row(
          title: l.font,
          child: DropdownButton<String>(
            value: appFonts.containsKey(settings.font) ? settings.font : defaultFont,
            items: [
              for (final MapEntry(key: id, value: family) in appFonts.entries)
                DropdownMenuItem(
                  value: id,
                  // Each choice is shown in its own typeface.
                  child: Text(
                    family ?? l.systemFont,
                    style: TextStyle(
                      fontFamily: family ?? (Platform.isWindows ? 'Segoe UI' : null),
                      fontSize: 16,
                    ),
                  ),
                ),
            ],
            onChanged: (value) {
              if (value != null) _updateSettings(context, (s) => s.copyWith(font: value));
            },
          ),
        ),
        Text(l.settingsInFile, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

final class _SecuritySection extends StatelessWidget {
  const _SecuritySection();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final controller = ControllerScope.of(context);
    final settings = controller.settings;
    return SectionCard(
      title: l.security,
      icon: Icons.shield_outlined,
      children: [
        _Row(
          title: l.autoLock,
          subtitle: l.autoLockHint,
          child: DropdownButton<int>(
            value: settings.autoLockSeconds,
            items: [
              for (final s in autoLockOptions)
                DropdownMenuItem(value: s, child: Text(l.autoLockOption(s))),
            ],
            onChanged: (value) {
              if (value != null) {
                _updateSettings(context, (s) => s.copyWith(autoLockSeconds: value));
              }
            },
          ),
        ),
        _Row(
          title: l.clipboardClear,
          subtitle: l.clipboardClearHint,
          child: DropdownButton<int>(
            value: settings.clipboardClearSeconds,
            items: [
              for (final s in clipboardClearOptions)
                DropdownMenuItem(value: s, child: Text(l.clipboardOption(s))),
            ],
            onChanged: (value) {
              if (value != null) {
                _updateSettings(context, (s) => s.copyWith(clipboardClearSeconds: value));
              }
            },
          ),
        ),
        if (controller.biometricAvailable)
          _Row(
            title: l.unlockWith(l.biometricName(Platform.operatingSystem)),
            subtitle: l.biometricHint,
            child: Switch(
              value: controller.biometricEnabled,
              onChanged: (on) async {
                try {
                  if (!on) {
                    await controller.disableBiometrics();
                  } else if (await controller.enableBiometrics(l.biometricEnablePrompt) &&
                      context.mounted) {
                    showMessage(context, l.biometricOn);
                  }
                } catch (error) {
                  if (context.mounted) showError(context, error);
                }
              },
            ),
          ),
        const Divider(height: 24),
        _Row(
          title: l.changePassword,
          subtitle: l.changePasswordHint,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.password, size: 18),
            label: Text(l.changePassword),
            onPressed: () =>
                showDialog<void>(context: context, builder: (_) => const _ChangePasswordDialog()),
          ),
        ),
        _Row(
          title: l.rotateRecoveryKey,
          subtitle: l.rotateRecoveryKeyHint,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.vpn_key_outlined, size: 18),
            label: Text(l.rotateRecoveryKey),
            onPressed: () => showRotateRecoveryKeyDialog(context),
          ),
        ),
      ],
    );
  }
}

final class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirmation = TextEditingController();
  var _busy = false;
  var _mismatch = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _mismatch = false);
    if (_busy || _current.text.isEmpty) return;
    if (!checkNewPassword(
      context,
      _next.text,
      _confirmation.text,
      () => setState(() => _mismatch = true),
    )) {
      return;
    }
    final controller = ControllerScope.read(context);
    final l = L.of(context);
    final key = await runTask(
      context,
      (busy) => setState(() => _busy = busy),
      () =>
          controller.vault.changePassword(currentPassword: _current.text, newPassword: _next.text),
    );
    if (key == null || !mounted) return;
    Navigator.pop(context);
    showMessage(context, l.passwordChanged);
    // The biometric secret belongs to the old password.
    await controller.refreshBiometrics(l.biometricEnablePrompt);
    controller.showRecoveryKey(key);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return AlertDialog(
      title: Text(l.changePassword),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.changePasswordHint),
              const SizedBox(height: 16),
              PasswordField(controller: _current, label: l.currentMasterPassword, enabled: !_busy),
              const SizedBox(height: 16),
              NewPasswordFields(
                password: _next,
                confirmation: _confirmation,
                enabled: !_busy,
                label: l.newMasterPassword,
                mismatch: _mismatch,
                onSubmitted: _submit,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(l.changePassword)),
      ],
    );
  }
}

/// Asks for the current password and issues a new recovery key (shown by the app root).
Future<void> showRotateRecoveryKeyDialog(BuildContext context) async {
  final l = L.of(context);
  final controller = ControllerScope.read(context);
  final password = await _askPassword(
    context,
    title: l.rotateRecoveryKey,
    body: l.rotateRecoveryKeyHint,
  );
  if (password == null || !context.mounted) return;
  final key = await runTask(context, (_) {}, () => controller.vault.rotateRecoveryKey(password));
  if (key != null) controller.showRecoveryKey(key);
}

Future<String?> _askPassword(BuildContext context, {required String title, required String body}) {
  final l = L.of(context);
  final field = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(body),
            const SizedBox(height: 16),
            PasswordField(
              controller: field,
              label: l.currentMasterPassword,
              autofocus: true,
              onSubmitted: (value) => Navigator.pop(context, value),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(
          onPressed: () => Navigator.pop(context, field.text),
          child: Text(l.continueLabel),
        ),
      ],
    ),
  ).whenComplete(field.dispose);
}

typedef _FileSecret = ({String? password, String? recoveryKey});

/// The password or recovery key of a vault file being imported.
Future<_FileSecret?> _askFileSecret(BuildContext context, {required bool outdated}) {
  final l = L.of(context);
  final field = TextEditingController();
  var recovery = false;
  return showDialog<_FileSecret>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        _FileSecret result() => recovery
            ? (password: null, recoveryKey: field.text)
            : (password: field.text, recoveryKey: null);
        return AlertDialog(
          title: Text(outdated ? l.addMissingEntries : l.importVaultFile),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NoticeBanner(
                  tone: NoticeTone.info,
                  text: outdated ? l.outdatedFile : l.filePasswordPrompt,
                ),
                const SizedBox(height: 16),
                PasswordField(
                  key: ValueKey(recovery),
                  controller: field,
                  label: recovery ? l.recoveryKey : l.filePassword,
                  monospace: recovery,
                  autofocus: true,
                  onSubmitted: (_) => Navigator.pop(context, result()),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() {
                      recovery = !recovery;
                      field.clear();
                    }),
                    child: Text(recovery ? l.usePasswordInstead : l.useRecoveryKeyInstead),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
            FilledButton(
              onPressed: () => Navigator.pop(context, result()),
              child: Text(outdated ? l.addMissingEntries : l.importVaultFile),
            ),
          ],
        );
      },
    ),
  ).whenComplete(field.dispose);
}

final class _DataSection extends StatefulWidget {
  const _DataSection();

  @override
  State<_DataSection> createState() => _DataSectionState();
}

class _DataSectionState extends State<_DataSection> {
  var _busy = false;

  void _setBusy(bool busy) => setState(() => _busy = busy);

  Future<void> _export() async {
    final controller = ControllerScope.read(context);
    final l = L.of(context);
    final saved = await runTask(context, _setBusy, controller.exportVaultFile);
    if (saved == true && mounted) showMessage(context, l.exported);
  }

  Future<void> _importVaultFile() async {
    final controller = ControllerScope.read(context);
    final vault = controller.vault;
    final l = L.of(context);
    final file = await runTask(context, _setBusy, () => pickTextFile(vaultFileTypes));
    if (file == null || !mounted) return;
    VaultFileInfo info;
    try {
      info = vault.inspectVaultFile(file.text);
    } catch (error) {
      showError(context, error);
      return;
    }
    _FileSecret? secret;
    if (info.needsPassword) {
      secret = await _askFileSecret(context, outdated: info.outdated);
      if (secret == null || !mounted) return;
    }
    ImportVaultFileResult? result;
    while (mounted) {
      try {
        _setBusy(true);
        result = await vault.importVaultFile(
          file.text,
          password: secret?.password,
          recoveryKey: secret?.recoveryKey,
          addOnlyIfOutdated: info.outdated,
        );
        break;
      } on PasswordBankException catch (error) {
        _setBusy(false);
        if (error.code == ErrorCode.invalidPassword && secret == null && mounted) {
          // The file uses another password: ask for it instead of failing.
          secret = await _askFileSecret(context, outdated: false);
          if (secret == null) return;
          continue;
        }
        if (mounted) showError(context, error);
        return;
      } finally {
        if (mounted) _setBusy(false);
      }
    }
    if (result == null || !mounted) return;
    if (result.keysReplaced) await controller.refreshBiometrics(l.biometricEnablePrompt);
    if (!mounted) return;
    final stats = result.stats;
    final lines = [
      if (stats.added + stats.updated + stats.removed == 0 && !stats.settingsChanged)
        l.mergedNothing
      else
        l.mergeResult(stats.added, stats.updated, stats.removed),
      if (stats.settingsChanged) l.settingsMerged,
      if (!result.sameVault) l.otherVault,
      if (result.keysReplaced) l.keysReplaced,
    ];
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.importVaultFile),
        content: Text(lines.join('\n\n')),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: Text(l.done))],
      ),
    );
  }

  Future<void> _importCsv() async {
    final vault = ControllerScope.read(context).vault;
    final l = L.of(context);
    final parsed = await runTask(context, _setBusy, () async {
      final file = await pickTextFile(csvFileTypes);
      return file == null ? null : importFromCsv(file.text, untitled: l.importedTitle);
    });
    if (parsed == null || !mounted) return;
    if (parsed.items.isEmpty) {
      showMessage(context, l.nothingToImport);
      return;
    }
    final go = await confirm(
      context,
      title: l.importCsv,
      body: l.csvReady(parsed.items.length, parsed.skipped),
      action: l.importCsv,
    );
    if (!go || !mounted) return;
    final result = await runTask(context, _setBusy, () async {
      // Categories named in the file (e.g. Bitwarden folders) are created when missing.
      final ids = {for (final c in vault.state.categories) c.name.toLowerCase(): c.id};
      final items = <VaultItemData>[];
      for (var i = 0; i < parsed.items.length; i++) {
        final name = parsed.categories[i];
        if (name == null) {
          items.add(parsed.items[i]);
          continue;
        }
        final id = ids[name.toLowerCase()] ??= (await vault.createCategory(name)).id;
        items.add(parsed.items[i].copyWith(categoryId: () => id));
      }
      return vault.importItems(items);
    });
    if (result != null && mounted) {
      showMessage(context, l.csvImported(result.added, result.duplicates));
    }
  }

  Future<void> _exportCsv() async {
    final controller = ControllerScope.read(context);
    final l = L.of(context);
    final go = await confirm(
      context,
      title: l.exportCsv,
      body: l.exportCsvWarning,
      action: l.exportCsv,
      destructive: true,
    );
    if (!go || !mounted) return;
    await runTask(context, _setBusy, controller.exportCsv);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final controller = ControllerScope.of(context);
    final theme = Theme.of(context);
    final lastExported = controller.state.lastExportedAt;
    return SectionCard(
      title: l.data,
      icon: Icons.sync_alt,
      children: [
        Text(l.vaultFile, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(l.vaultFileHint, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        Text(
          lastExported == null
              ? l.notExportedYet
              : l.lastExported(formatDateTime(context, lastExported)),
          style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _export,
              icon: const Icon(Icons.upload_file, size: 18),
              label: Text(l.exportVaultFile),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _importVaultFile,
              icon: const Icon(Icons.merge_type, size: 18),
              label: Text(l.importVaultFile),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(l.importVaultFileHint, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: controller.prefs.exportReminders,
          title: Text(l.exportReminders, style: theme.textTheme.titleSmall),
          subtitle: Text(l.exportRemindersHint, style: theme.textTheme.bodySmall),
          onChanged: (on) => controller.updatePrefs((p) => p.copyWith(exportReminders: on)),
        ),
        if (isDesktop) ...[
          const Divider(height: 28),
          _AutoBackupRows(busy: _busy, setBusy: _setBusy),
        ],
        const Divider(height: 28),
        Text(l.csv, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(l.importCsvHint, style: theme.textTheme.bodySmall),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _busy ? null : _importCsv,
              icon: const Icon(Icons.file_download_outlined, size: 18),
              label: Text(l.importCsv),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _exportCsv,
              icon: const Icon(Icons.warning_amber_rounded, size: 18),
              label: Text(l.exportCsv),
            ),
          ],
        ),
      ],
    );
  }
}

final class _AutoBackupRows extends StatelessWidget {
  const _AutoBackupRows({required this.busy, required this.setBusy});
  final bool busy;
  final void Function(bool) setBusy;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final controller = ControllerScope.of(context);
    final theme = Theme.of(context);
    final prefs = controller.prefs;
    final folder = prefs.backupFolder;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.autoBackup, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(l.autoBackupHint, style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        Text(
          folder ?? l.backupOff,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontFamily: folder == null ? null : 'monospace',
          ),
        ),
        if (controller.lastBackupError != null)
          Text(
            l.backupFailed(controller.lastBackupError!),
            style: TextStyle(color: theme.colorScheme.error),
          )
        else if (controller.lastBackupAt != null)
          Text(
            l.lastBackup(formatDateTime(context, isoTimestamp(controller.lastBackupAt!))),
            style: theme.textTheme.bodySmall,
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      final chosen = await pickFolder();
                      if (chosen == null) return;
                      await controller.updatePrefs((p) => p.copyWith(backupFolder: () => chosen));
                      await controller.backupNow();
                    },
              icon: const Icon(Icons.folder_outlined, size: 18),
              label: Text(l.chooseFolder),
            ),
            if (folder != null) ...[
              OutlinedButton.icon(
                onPressed: busy ? null : () => runTask(context, setBusy, controller.backupNow),
                icon: const Icon(Icons.backup_outlined, size: 18),
                label: Text(l.backupNow),
              ),
              DropdownButton<int>(
                value: prefs.backupKeep,
                items: [
                  for (final days in DevicePrefs.backupKeepOptions)
                    DropdownMenuItem(value: days, child: Text(l.backupKeep(days))),
                ],
                onChanged: (days) {
                  if (days != null) controller.updatePrefs((p) => p.copyWith(backupKeep: days));
                },
              ),
              TextButton(
                onPressed: () =>
                    controller.updatePrefs((p) => p.copyWith(backupFolder: () => null)),
                child: Text(l.turnOff),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

final class _DangerSection extends StatelessWidget {
  const _DangerSection();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final theme = Theme.of(context);
    return SectionCard(
      title: l.dangerZone,
      icon: Icons.report_outlined,
      children: [
        Text(l.removeVaultBody, style: theme.textTheme.bodySmall),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: theme.colorScheme.error),
            icon: const Icon(Icons.delete_forever_outlined, size: 18),
            label: Text(l.removeVaultFromDevice),
            onPressed: () => showRemoveVaultDialog(context),
          ),
        ),
      ],
    );
  }
}

Future<void> showRemoveVaultDialog(BuildContext context) async {
  final l = L.of(context);
  final controller = ControllerScope.read(context);
  final field = TextEditingController();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final ok =
            field.text.trim().toUpperCase() == l.confirmWord || field.text.trim() == l.confirmWord;
        final scheme = Theme.of(context).colorScheme;
        return AlertDialog(
          title: Text(l.removeVaultFromDevice),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NoticeBanner(tone: NoticeTone.danger, text: l.removeVaultBody),
                const SizedBox(height: 16),
                TextField(
                  controller: field,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(labelText: l.typeToConfirm),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l.cancel)),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: scheme.error,
                foregroundColor: scheme.onError,
              ),
              onPressed: ok ? () => Navigator.pop(context, true) : null,
              child: Text(l.removeVaultFromDevice),
            ),
          ],
        );
      },
    ),
  );
  field.dispose();
  if (confirmed != true || !context.mounted) return;
  await runTask(context, (_) {}, () async {
    await controller.disableBiometrics();
    await controller.vault.removeLocalVault();
  });
}

final class _AboutSection extends StatelessWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final controller = ControllerScope.of(context);
    return SectionCard(
      title: l.about,
      icon: Icons.info_outline,
      children: [
        Text('${l.appName} · ${l.version(appVersion)}'),
        const SizedBox(height: 6),
        Text(l.aboutBody, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
        if (controller.argon2Ok)
          Text(l.selfTestPassed, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

const appVersion = '1.0.0';
