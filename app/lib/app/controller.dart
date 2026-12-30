import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:password_bank_core/password_bank_core.dart';

import '../platform/auto_backup.dart';
import '../platform/biometrics.dart';
import '../platform/device_prefs.dart';
import '../platform/files.dart';
import '../platform/secure_clipboard.dart';
import '../platform/vault_storage.dart';

/// Everything the screens need: the vault, device-only preferences, auto-lock, the clipboard
/// and backups.
final class AppController extends ChangeNotifier {
  AppController({
    required this.vault,
    required this._prefsStore,
    required this._prefs,
    required this.argon2Ok,
    this.storageNotice,
    this.biometrics,
    this.biometricAvailable = false,
  }) {
    // ignore: prefer_initializing_formals
    vault.addListener(_onVaultChanged);
    _lastStatus = vault.state.status;
    _lastModified = vault.state.modifiedAt;
  }

  final LocalVault vault;
  final DevicePrefsStore _prefsStore;
  final clipboard = SecureClipboard();
  final _backup = AutoBackup();

  /// The native Argon2id reproduced its known answers (otherwise keys are never derived).
  final bool argon2Ok;

  /// Why a vault stored here could not be opened (shown once on the welcome screen).
  StorageNotice? storageNotice;

  DevicePrefs _prefs;
  DevicePrefs get prefs => _prefs;

  VaultState get state => vault.state;
  VaultSettings get settings => vault.state.settings;

  /// Result of the last automatic backup (null = none yet in this session).
  String? lastBackupError;
  DateTime? lastBackupAt;

  VaultStatus? _lastStatus;
  String? _lastModified;

  /// A new recovery key to show once (memory only; the vault remembers it wasn't confirmed).
  String? pendingRecoveryKey;

  void showRecoveryKey(String key) {
    pendingRecoveryKey = key;
    notifyListeners();
  }

  void clearRecoveryKey() {
    pendingRecoveryKey = null;
    notifyListeners();
  }

  void _onVaultChanged() {
    final state = vault.state;
    if (state.status != VaultStatus.unlocked && _lastStatus == VaultStatus.unlocked) {
      unawaited(clipboard.clear());
      _stopAutoLock();
      pendingRecoveryKey = null;
    }
    if (state.status == VaultStatus.unlocked && _lastStatus != VaultStatus.unlocked) {
      recordActivity();
      _startAutoLock();
    }
    if (state.status == VaultStatus.unlocked &&
        state.modifiedAt != _lastModified &&
        _lastModified != null) {
      _scheduleBackup();
    }
    _lastStatus = state.status;
    _lastModified = state.modifiedAt;
    notifyListeners();
  }

  Future<void> updatePrefs(DevicePrefs Function(DevicePrefs prefs) change) async {
    _prefs = change(_prefs);
    notifyListeners();
    await _prefsStore.save(_prefs);
  }

  // ---- auto-lock ---------------------------------------------------------------------------

  /// Seconds before an inactivity lock in which the app warns (and offers to stay unlocked).
  static const warningSeconds = 30;

  final _idle = Stopwatch();
  DateTime _lastActivityWall = DateTime.now();
  Timer? _ticker;
  Stopwatch? _background;
  DateTime? _backgroundWall;

  /// Seconds left before the inactivity lock while the warning is due, otherwise null.
  int? lockWarning;

  void recordActivity() {
    _idle
      ..reset()
      ..start();
    _lastActivityWall = DateTime.now();
    if (lockWarning != null) {
      lockWarning = null;
      notifyListeners();
    }
  }

  void _startAutoLock() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _stopAutoLock() {
    _ticker?.cancel();
    _ticker = null;
    lockWarning = null;
  }

  /// Two clocks: the wall clock can be set back by whoever holds the device, the monotonic one
  /// may pause while it sleeps. Whichever says more time has passed counts.
  int _idleSeconds() {
    final wall = DateTime.now().difference(_lastActivityWall);
    if (wall.isNegative) return 1 << 30;
    final monotonic = _idle.elapsed;
    return (wall > monotonic ? wall : monotonic).inSeconds;
  }

  void _tick() {
    final timeout = settings.autoLockSeconds;
    // Never lock (and lose the key) while a new recovery key is on screen.
    if (pendingRecoveryKey != null) recordActivity();
    if (state.status != VaultStatus.unlocked || timeout <= 0) {
      if (lockWarning != null) {
        lockWarning = null;
        notifyListeners();
      }
      return;
    }
    final remaining = timeout - _idleSeconds();
    if (remaining <= 0) {
      lock();
      return;
    }
    final warning = timeout >= 60 && remaining <= warningSeconds ? remaining : null;
    if (warning != lockWarning) {
      lockWarning = warning;
      notifyListeners();
    }
  }

  /// The app went to the background or the window was minimized.
  void onBackground() {
    if (state.status != VaultStatus.unlocked || pendingRecoveryKey != null) return;
    if (settings.autoLockSeconds == 0) {
      lock();
      return;
    }
    _background = Stopwatch()..start();
    _backgroundWall = DateTime.now();
  }

  void onForeground() {
    final background = _background;
    final wall = _backgroundWall;
    _background = null;
    _backgroundWall = null;
    if (background == null || wall == null || state.status != VaultStatus.unlocked) return;
    final timeout = settings.autoLockSeconds;
    final wallAway = DateTime.now().difference(wall);
    final away = wallAway > background.elapsed ? wallAway : background.elapsed;
    if (timeout >= 0 && (wallAway.isNegative || away.inSeconds >= timeout)) lock();
  }

  void lock() {
    _stopAutoLock();
    vault.lock();
  }

  // ---- biometric unlock ----------------------------------------------------------------------

  /// Windows Hello / Face ID / fingerprint, if this platform has it.
  final Biometrics? biometrics;

  /// Set up on this device and usable.
  final bool biometricAvailable;

  bool get biometricEnabled => biometricAvailable && _prefs.biometricUnlock;

  /// Stores the vault's unlock secret behind biometrics. False when the user cancelled.
  Future<bool> enableBiometrics(String prompt) async {
    final biometrics = this.biometrics;
    if (biometrics == null) return false;
    final ok = await biometrics.enable(vault.getBiometricUnlockSecret(), prompt: prompt);
    if (ok) await updatePrefs((p) => p.copyWith(biometricUnlock: true));
    return ok;
  }

  Future<void> disableBiometrics() async {
    await biometrics?.disable();
    if (_prefs.biometricUnlock) await updatePrefs((p) => p.copyWith(biometricUnlock: false));
  }

  /// Unlocks with biometrics. False when the stored secret no longer works (the password
  /// changed elsewhere, or biometrics were re-enrolled): biometric unlock is then turned off.
  /// Throws [BiometricCancelled] when the user dismissed the prompt.
  Future<bool> unlockWithBiometrics(String prompt) async {
    final secret = await biometrics?.unlock(prompt: prompt);
    if (secret == null) {
      await disableBiometrics();
      return false;
    }
    try {
      await vault.unlockWithBiometricSecret(secret);
      return true;
    } on PasswordBankException catch (error) {
      if (error.code != ErrorCode.invalidPassword) rethrow;
      await disableBiometrics();
      return false;
    }
  }

  /// After the password changed (here, by recovery or by importing a newer file) the stored
  /// secret is stale: store the new one, or turn biometric unlock off if that isn't possible.
  Future<void> refreshBiometrics(String prompt) async {
    if (!_prefs.biometricUnlock) return;
    try {
      if (await enableBiometrics(prompt)) return;
    } catch (_) {
      // Fall through.
    }
    await disableBiometrics();
  }
  // ---- clipboard -----------------------------------------------------------------------------

  Future<void> copySecret(String text) =>
      clipboard.copy(text, clearAfterSeconds: settings.clipboardClearSeconds);

  // ---- export and backup ---------------------------------------------------------------------

  /// Saves the encrypted vault file where the user chooses. False if they cancelled.
  Future<bool> exportVaultFile() async {
    final file = await vault.exportVaultFile();
    final saved = await saveTextFile(
      suggestedName: file.fileName,
      content: file.text,
      types: vaultFileTypes,
    );
    if (saved) await vault.markExported();
    return saved;
  }

  /// Saves a plaintext CSV of all entries outside the recycle bin.
  Future<bool> exportCsv() async {
    final csv = exportToCsv(
      vault.getExportableItems(),
      categoryNames: {for (final c in state.categories) c.id: c.name},
    );
    return saveTextFile(
      suggestedName: 'password-bank-${fileTimestamp().substring(0, 10)}.csv',
      content: csv,
      types: csvFileTypes,
    );
  }

  bool get backupEnabled => isDesktop && _prefs.backupFolder != null;

  void _scheduleBackup() {
    if (!backupEnabled) return;
    _backup.schedule(backupNow);
  }

  /// Writes a backup right away (also used by "Back up now").
  Future<void> backupNow() async {
    final folder = _prefs.backupFolder;
    if (folder == null || state.status != VaultStatus.unlocked) return;
    try {
      final file = await vault.exportVaultFile();
      await AutoBackup.write(folder: folder, text: file.text, keep: _prefs.backupKeep);
      await vault.markExported();
      lastBackupAt = DateTime.now();
      lastBackupError = null;
    } catch (error) {
      lastBackupError = error.toString();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    vault.removeListener(_onVaultChanged);
    _stopAutoLock();
    _backup.cancel();
    super.dispose();
  }
}
