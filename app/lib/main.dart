import 'dart:io';

import 'package:flutter/material.dart';
import 'package:password_bank_core/password_bank_core.dart';
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/controller.dart';
import 'platform/biometrics.dart';
import 'platform/device_prefs.dart';
import 'platform/device_secrets.dart';
import 'platform/files.dart';
import 'platform/instance_lock.dart';
import 'platform/vault_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final Directory support;
  try {
    // Windows: the local (non-roaming) profile; the vault belongs to this computer.
    final local = Platform.isWindows ? Platform.environment['LOCALAPPDATA'] : null;
    support = local != null && local.isNotEmpty
        ? Directory('$local${Platform.pathSeparator}Password Bank')
        : await getApplicationSupportDirectory();
    await support.create(recursive: true);
  } catch (_) {
    runApp(BlockingApp(title: (l) => l.startupFailedTitle, body: (l) => l.startupFailedBody));
    return;
  }

  if (isDesktop && !acquireInstanceLock(support)) {
    runApp(BlockingApp(title: (l) => l.alreadyRunningTitle, body: (l) => l.alreadyRunningBody));
    return;
  }

  try {
    final argon2Ok = await selfTestArgon2id();
    final secrets = platformDeviceSecrets(support);
    final storage = VaultFileStorage(
      Directory('${support.path}${Platform.pathSeparator}vault'),
      secrets,
    );
    final biometrics = platformBiometrics(secrets);
    final biometricAvailable = await biometrics?.isAvailable() ?? false;
    final prefsStore = DevicePrefsStore(support);
    final prefs = await prefsStore.load();
    final vault = LocalVault(storage: storage);
    await vault.init();
    final controller = AppController(
      vault: vault,
      prefsStore: prefsStore,
      prefs: prefs,
      argon2Ok: argon2Ok,
      storageNotice: storage.takeNotice(),
      biometrics: biometrics,
      biometricAvailable: biometricAvailable,
    );
    runApp(PasswordBankApp(controller: controller));
  } catch (error, stack) {
    debugPrint('Startup failed: $error\n$stack');
    runApp(BlockingApp(title: (l) => l.startupFailedTitle, body: (l) => l.startupFailedBody));
  }
}
