import 'dart:io';

import 'package:flutter/material.dart';
import 'package:password_bank_core/password_bank_core.dart';

import '../app/l10n.dart';
import '../platform/biometrics.dart';
import '../platform/files.dart';
import '../platform/vault_storage.dart';
import 'common.dart';

/// New master password + confirmation, with the strength meter and the rules.
final class NewPasswordFields extends StatefulWidget {
  const NewPasswordFields({
    super.key,
    required this.password,
    required this.confirmation,
    required this.enabled,
    this.label,
    this.onSubmitted,
    this.mismatch = false,
  });

  final TextEditingController password;
  final TextEditingController confirmation;
  final bool enabled;
  final String? label;
  final VoidCallback? onSubmitted;
  final bool mismatch;

  @override
  State<NewPasswordFields> createState() => _NewPasswordFieldsState();
}

class _NewPasswordFieldsState extends State<NewPasswordFields> {
  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final text = widget.password.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PasswordField(
          controller: widget.password,
          label: widget.label ?? l.masterPassword,
          enabled: widget.enabled,
          autofocus: true,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        if (text.isNotEmpty) ...[
          StrengthMeter(result: estimatePasswordStrength(text)),
          const SizedBox(height: 10),
        ],
        Text(l.masterPasswordRules, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 14),
        PasswordField(
          controller: widget.confirmation,
          label: l.confirmMasterPassword,
          enabled: widget.enabled,
          errorText: widget.mismatch ? l.passwordsDontMatch : null,
          onSubmitted: (_) => widget.onSubmitted?.call(),
        ),
      ],
    );
  }
}

/// Checks a new master password; shows the reason and returns false if it can't be used.
bool checkNewPassword(
  BuildContext context,
  String password,
  String confirmation,
  void Function() markMismatch,
) {
  if (!isAcceptableMasterPassword(password)) {
    showError(context, PasswordBankException(ErrorCode.weakPassword));
    return false;
  }
  if (password != confirmation) {
    markMismatch();
    return false;
  }
  return true;
}

final class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final controller = ControllerScope.of(context);
    final theme = Theme.of(context);
    final notice = controller.storageNotice;
    return NarrowPage(
      children: [
        const Center(child: AppLogo(size: 72)),
        const SizedBox(height: 20),
        Text(
          l.appName,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          l.tagline,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 28),
        if (notice != null) ...[
          NoticeBanner(
            tone: NoticeTone.danger,
            text: notice == StorageNotice.deviceKeyLost ? l.deviceKeyLost : l.storageUnreadable,
          ),
          const SizedBox(height: 16),
        ],
        _ChoiceCard(
          icon: Icons.add_circle_outline,
          title: l.createVault,
          body: l.createVaultHint,
          onTap: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => const CreateVaultScreen())),
        ),
        const SizedBox(height: 12),
        _ChoiceCard(
          icon: Icons.file_open_outlined,
          title: l.openVaultFile,
          body: l.openVaultFileHint,
          onTap: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => const OpenVaultFileScreen())),
        ),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.language, size: 18),
            const SizedBox(width: 8),
            DropdownButton<AppLanguage>(
              value: controller.settings.language,
              underline: const SizedBox.shrink(),
              items: [
                DropdownMenuItem(value: AppLanguage.system, child: Text(l.languageSystem)),
                const DropdownMenuItem(value: AppLanguage.tr, child: Text('Türkçe')),
                const DropdownMenuItem(value: AppLanguage.en, child: Text('English')),
              ],
              onChanged: (language) {
                if (language != null) {
                  controller.vault.updateSettings((s) => s.copyWith(language: language));
                }
              },
            ),
          ],
        ),
      ],
    );
  }
}

final class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, size: 30, color: theme.colorScheme.primary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      body,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

final class CreateVaultScreen extends StatefulWidget {
  const CreateVaultScreen({super.key});

  @override
  State<CreateVaultScreen> createState() => _CreateVaultScreenState();
}

class _CreateVaultScreenState extends State<CreateVaultScreen> {
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  var _busy = false;
  var _mismatch = false;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _mismatch = false);
    if (_busy ||
        !checkNewPassword(
          context,
          _password.text,
          _confirmation.text,
          () => setState(() => _mismatch = true),
        )) {
      return;
    }
    final controller = ControllerScope.read(context);
    final recoveryKey = await runTask(
      context,
      (busy) => setState(() => _busy = busy),
      () => controller.vault.createVault(_password.text),
    );
    if (recoveryKey != null) controller.showRecoveryKey(recoveryKey);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return NarrowPage(
      showBack: true,
      children: [
        Text(
          l.createTitle,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(l.createBody),
        const SizedBox(height: 20),
        NewPasswordFields(
          password: _password,
          confirmation: _confirmation,
          enabled: !_busy,
          mismatch: _mismatch,
          onSubmitted: _submit,
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy ? const _Spinner() : Text(l.createVault),
        ),
      ],
    );
  }
}

final class OpenVaultFileScreen extends StatefulWidget {
  const OpenVaultFileScreen({super.key});

  @override
  State<OpenVaultFileScreen> createState() => _OpenVaultFileScreenState();
}

class _OpenVaultFileScreenState extends State<OpenVaultFileScreen> {
  final _password = TextEditingController();
  PickedFile? _file;
  var _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final picked = await runTask(context, (busy) => setState(() => _busy = busy), () async {
      final file = await pickTextFile(vaultFileTypes);
      if (file != null && !isVaultFile(file.text)) {
        throw PasswordBankException(ErrorCode.invalidVaultFile);
      }
      return file;
    });
    if (picked != null) setState(() => _file = picked);
  }

  Future<void> _open() async {
    final file = _file;
    if (file == null || _password.text.isEmpty || _busy) return;
    final vault = ControllerScope.read(context).vault;
    await runTask(
      context,
      (busy) => setState(() => _busy = busy),
      () => vault.openVaultFile(file.text, _password.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final file = _file;
    return NarrowPage(
      showBack: true,
      children: [
        Text(
          l.openFileTitle,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(l.openVaultFileHint),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: _busy ? null : _pick,
          icon: const Icon(Icons.folder_open_outlined),
          label: Text(file?.name ?? l.choose, overflow: TextOverflow.ellipsis),
        ),
        if (file != null) ...[
          const SizedBox(height: 16),
          PasswordField(
            controller: _password,
            label: l.filePassword,
            autofocus: true,
            enabled: !_busy,
            onSubmitted: (_) => _open(),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _open,
            child: _busy ? const _Spinner() : Text(l.open),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => RecoverScreen(fileText: file.text)),
                  ),
            child: Text(l.forgotPassword),
          ),
        ],
      ],
    );
  }
}

final class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key});

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _password = TextEditingController();
  var _busy = false;

  @override
  void initState() {
    super.initState();
    // The biometric prompt opens by itself once each time the vault locks.
    if (ControllerScope.read(context).biometricEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _unlockWithBiometrics();
      });
    }
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _unlockWithBiometrics() async {
    if (_busy) return;
    final controller = ControllerScope.read(context);
    final l = L.of(context);
    final ok = await runTask(context, (busy) => setState(() => _busy = busy), () async {
      try {
        return await controller.unlockWithBiometrics(l.biometricPrompt);
      } on BiometricCancelled {
        return true; // Dismissed: just stay on this screen.
      }
    });
    if (ok == false && mounted) showMessage(context, l.biometricInvalidated);
  }

  Future<void> _unlock() async {
    if (_password.text.isEmpty || _busy) return;
    final vault = ControllerScope.read(context).vault;
    final ok = await runTask(context, (busy) => setState(() => _busy = busy), () async {
      await vault.unlock(_password.text);
      return true;
    });
    if (ok == null && mounted) _password.clear();
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final theme = Theme.of(context);
    return NarrowPage(
      children: [
        const Center(child: AppLogo(size: 64)),
        const SizedBox(height: 16),
        Text(
          l.unlockTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 24),
        PasswordField(
          controller: _password,
          label: l.masterPassword,
          autofocus: true,
          enabled: !_busy,
          onSubmitted: (_) => _unlock(),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy ? null : _unlock,
          icon: _busy ? const _Spinner() : const Icon(Icons.lock_open),
          label: Text(_busy ? l.unlocking : l.unlock),
        ),
        if (ControllerScope.of(context).biometricEnabled) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _unlockWithBiometrics,
            icon: const Icon(Icons.fingerprint),
            label: Text(l.unlockWith(l.biometricName(Platform.operatingSystem))),
          ),
        ],
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy
              ? null
              : () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => const RecoverScreen())),
          child: Text(l.forgotPassword),
        ),
      ],
    );
  }
}

final class RecoverScreen extends StatefulWidget {
  const RecoverScreen({super.key, this.fileText});

  /// A vault file to recover (when this device has no vault yet).
  final String? fileText;

  @override
  State<RecoverScreen> createState() => _RecoverScreenState();
}

class _RecoverScreenState extends State<RecoverScreen> {
  final _recoveryKey = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  var _busy = false;
  var _mismatch = false;

  @override
  void dispose() {
    _recoveryKey.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _mismatch = false);
    if (_busy || _recoveryKey.text.trim().isEmpty) return;
    if (!checkNewPassword(
      context,
      _password.text,
      _confirmation.text,
      () => setState(() => _mismatch = true),
    )) {
      return;
    }
    final controller = ControllerScope.read(context);
    final prompt = L.of(context).biometricEnablePrompt;
    final next = await runTask(
      context,
      (busy) => setState(() => _busy = busy),
      () => controller.vault.recover(
        recoveryKey: _recoveryKey.text,
        newPassword: _password.text,
        fileText: widget.fileText,
      ),
    );
    if (next == null) return;
    if (widget.fileText == null) {
      await controller.refreshBiometrics(prompt);
    }
    controller.showRecoveryKey(next);
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return NarrowPage(
      showBack: true,
      children: [
        Text(
          l.recoverTitle,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(l.recoverBody),
        const SizedBox(height: 20),
        PasswordField(
          controller: _recoveryKey,
          label: l.recoveryKey,
          monospace: true,
          enabled: !_busy,
        ),
        const SizedBox(height: 16),
        NewPasswordFields(
          password: _password,
          confirmation: _confirmation,
          enabled: !_busy,
          label: l.newMasterPassword,
          mismatch: _mismatch,
          onSubmitted: _submit,
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy ? const _Spinner() : Text(l.setNewPassword),
        ),
      ],
    );
  }
}

/// Shown right after a vault is created or its credentials change, until the user confirms.
final class RecoveryKeyScreen extends StatelessWidget {
  const RecoveryKeyScreen({super.key, required this.recoveryKey});
  final String recoveryKey;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final controller = ControllerScope.read(context);
    return PopScope(
      canPop: false,
      child: NarrowPage(
        children: [
          Text(
            l.recoveryKeyTitle,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          RecoveryKeyPanel(
            recoveryKey: recoveryKey,
            onConfirmed: () async {
              await controller.vault.confirmRecoveryKey();
              controller.clearRecoveryKey();
            },
          ),
        ],
      ),
    );
  }
}

final class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) =>
      const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));
}

/// Startup problems that prevent using the vault at all.
final class BlockingScreen extends StatelessWidget {
  const BlockingScreen({super.key, required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return NarrowPage(
      children: [
        Icon(Icons.gpp_bad_outlined, size: 56, color: theme.colorScheme.error),
        const SizedBox(height: 16),
        Text(title, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(body, textAlign: TextAlign.center),
      ],
    );
  }
}
