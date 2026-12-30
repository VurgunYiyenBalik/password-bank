import 'dart:convert';

import 'package:password_bank_core/password_bank_core.dart';
import 'package:password_bank_core/src/crypto/keys.dart';
import 'package:password_bank_core/src/vault/vault_file.dart';
import 'package:test/test.dart';

import 'crypto_test.dart' show fastKdf, throwsCode;

const password = 'correct horse battery staple';
const newPassword = 'violet tractor whispers loudly';

final class Clock {
  Clock([DateTime? start]) : time = start ?? DateTime.utc(2026, 11, 15, 12);
  DateTime time;
  DateTime now() => time;
  void advance([int minutes = 1]) => time = time.add(Duration(minutes: minutes));
}

final class Device {
  Device(this.vault, this.storage);
  final LocalVault vault;
  final MemoryStorage storage;
}

Future<Device> device({MemoryStorage? storage, Clock? clock}) async {
  final store = storage ?? MemoryStorage();
  final vault = LocalVault(storage: store, kdf: fastKdf, now: clock?.now);
  await vault.init();
  return Device(vault, store);
}

List<String> titles(LocalVault vault) =>
    [for (final item in vault.state.items) item.data.title]..sort();

Future<String> exported(LocalVault vault) async => (await vault.exportVaultFile()).text;

void main() {
  test('creates, locks and unlocks a vault without storing any plaintext', () async {
    final d = await device();
    expect(d.vault.state.status, VaultStatus.empty);
    final recoveryKey = await d.vault.createVault(password);
    expect(recoveryKey, matches(RegExp(r'^([A-Z2-7]{4}-){7}[A-Z2-7]{4}$')));
    expect(d.vault.state.status, VaultStatus.unlocked);

    await d.vault.createItem(
      VaultItemData(title: 'GitHub', username: 'engin', password: 's3cret-value'),
    );
    final stored = d.storage.values[VaultStorageKeys.file]!;
    expect(stored, isNot(contains('GitHub')));
    expect(stored, isNot(contains('s3cret-value')));
    expect(d.storage.values.values.join(), isNot(contains('s3cret-value')));

    d.vault.lock();
    expect(d.vault.state.status, VaultStatus.locked);
    expect(d.vault.state.items, isEmpty);
    await expectLater(
      d.vault.unlock('wrong password entirely'),
      throwsCode(ErrorCode.invalidPassword),
    );
    await d.vault.unlock(password);
    expect(titles(d.vault), ['GitHub']);

    final restarted = await device(storage: d.storage);
    expect(restarted.vault.state.status, VaultStatus.locked);
    await restarted.vault.unlock(password);
    expect(titles(restarted.vault), ['GitHub']);
  });

  test('refuses weak master passwords and a second vault on the same device', () async {
    final d = await device();
    for (final weak in ['Galatasaray1905', 'short', 'aaaaaaaaaaaaaaaaaaaa', 'qwertyuiop123456']) {
      await expectLater(d.vault.createVault(weak), throwsCode(ErrorCode.weakPassword));
    }
    await d.vault.createVault(password);
    await expectLater(d.vault.createVault(password), throwsCode(ErrorCode.vaultExists));
  });

  test('manages entries, the recycle bin and CSV-style imports', () async {
    final d = await device();
    await d.vault.createVault(password);
    final a = await d.vault.createItem(VaultItemData(title: 'A'));
    final b = await d.vault.createItem(VaultItemData(title: '  B  '));
    expect(b.data.title, 'B');
    await d.vault.updateItem(a.id, a.data.copyWith(title: 'A2'));
    expect((await d.vault.setFavorite(a.id, true)).data.favorite, isTrue);
    await d.vault.trashItem(b.id);
    expect(d.vault.getItem(b.id)!.deletedAt, isNotNull);
    await d.vault.restoreItem(b.id);
    expect(d.vault.getItem(b.id)!.deletedAt, isNull);
    await d.vault.trashItem(b.id);
    expect(await d.vault.emptyTrash(), 1);
    expect(titles(d.vault), ['A2']);

    final first = await d.vault.importItems([
      VaultItemData(title: 'C'),
      VaultItemData(title: 'D', password: 'x'),
      VaultItemData(title: 'D', password: 'x'),
    ]);
    expect((first.added, first.duplicates), (2, 1));
    // Importing the same file again adds nothing (fix: used to duplicate every entry).
    final again = await d.vault.importItems([
      VaultItemData(title: 'C'),
      VaultItemData(title: 'D', password: 'x'),
    ]);
    expect((again.added, again.duplicates), (0, 2));

    await d.vault.purgeItem(a.id);
    expect([for (final item in d.vault.getExportableItems()) item.title]..sort(), ['C', 'D']);
    await expectLater(
      d.vault.updateItem(a.id, VaultItemData(title: 'gone')),
      throwsCode(ErrorCode.notFound),
    );
    await expectLater(
      d.vault.createItem(VaultItemData(title: '   ')),
      throwsCode(ErrorCode.validation),
    );
    await expectLater(
      d.vault.createItem(VaultItemData(title: 'x', notes: 'n' * (ItemLimits.notes + 1))),
      throwsCode(ErrorCode.validation),
    );
  });

  test('restores entries, recycle bin and settings from one exported file', () async {
    final clock = Clock();
    final pc = await device(clock: clock);
    await pc.vault.createVault(password);
    await pc.vault.createItem(VaultItemData(title: 'Mail', password: 'p1'));
    final trashed = await pc.vault.createItem(VaultItemData(title: 'Old'));
    await pc.vault.trashItem(trashed.id);
    await pc.vault.updateSettings(
      (s) => s.copyWith(
        theme: AppTheme.dark,
        accent: '#7c3aed',
        language: AppLanguage.tr,
        autoLockSeconds: 900,
        clipboardClearSeconds: 60,
        generator: const GeneratorOptions(length: 32, symbols: false),
      ),
    );
    final file = await exported(pc.vault);

    // The computer is lost; the file opens on a brand-new phone with everything in place.
    final phone = await device(clock: clock);
    await phone.vault.openVaultFile(file, password);
    expect(titles(phone.vault), ['Mail', 'Old']);
    expect(phone.vault.state.items.where((item) => item.isTrashed).single.data.title, 'Old');
    final settings = phone.vault.state.settings;
    expect(settings.theme, AppTheme.dark);
    expect(settings.accent, '#7C3AED');
    expect(settings.language, AppLanguage.tr);
    expect(settings.autoLockSeconds, 900);
    expect(settings.clipboardClearSeconds, 60);
    expect(settings.generator, const GeneratorOptions(length: 32, symbols: false));

    // The lock screen knows the theme and language before unlocking.
    phone.vault.lock();
    final restarted = await device(storage: phone.storage);
    expect(restarted.vault.state.settings.theme, AppTheme.dark);
    expect(restarted.vault.state.settings.language, AppLanguage.tr);
  });

  test('marks the vault as exported only after the file was saved', () async {
    final d = await device();
    await d.vault.createVault(password);
    await d.vault.createItem(VaultItemData(title: 'A'));
    expect(exportReminder(d.vault.state), ExportReminder.neverExported);
    final file = await d.vault.exportVaultFile();
    expect(file.fileName, matches(RegExp(r'^password-bank-\d{4}-\d{2}-\d{2}\.pbvault$')));
    // The save dialog was cancelled: still not exported (fix: the reminder used to disappear).
    expect(d.vault.state.lastExportedAt, isNull);
    expect(exportReminder(d.vault.state), ExportReminder.neverExported);
    await d.vault.markExported();
    expect(exportReminder(d.vault.state), ExportReminder.none);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await d.vault.createItem(VaultItemData(title: 'B'));
    expect(exportReminder(d.vault.state), ExportReminder.unexportedChanges);
  });

  test('keeps reminding until the new recovery key is confirmed', () async {
    final d = await device();
    await d.vault.createVault(password);
    expect(d.vault.state.recoveryKeyConfirmed, isFalse);
    await d.vault.confirmRecoveryKey();
    expect(d.vault.state.recoveryKeyConfirmed, isTrue);

    // The app is killed while the new key is on screen: after restarting it still knows.
    await d.vault.changePassword(currentPassword: password, newPassword: newPassword);
    expect(d.vault.state.recoveryKeyConfirmed, isFalse);
    final restarted = await device(storage: d.storage);
    await restarted.vault.unlock(newPassword);
    expect(restarted.vault.state.recoveryKeyConfirmed, isFalse);
    final fresh = await restarted.vault.rotateRecoveryKey(newPassword);
    await restarted.vault.confirmRecoveryKey();
    restarted.vault.lock();
    await restarted.vault.recover(recoveryKey: fresh, newPassword: password);
    expect(restarted.vault.state.recoveryKeyConfirmed, isFalse);
  });

  test('moves a vault to another device and merges changes made on both', () async {
    final clock = Clock();
    final phone = await device(clock: clock);
    await phone.vault.createVault(password);
    final shared = await phone.vault.createItem(VaultItemData(title: 'Shared'));
    final doomed = await phone.vault.createItem(VaultItemData(title: 'Doomed'));

    final pc = await device(clock: clock);
    final first = await exported(phone.vault);
    await expectLater(
      pc.vault.openVaultFile(first, 'nope nope nope'),
      throwsCode(ErrorCode.invalidPassword),
    );
    await pc.vault.openVaultFile(first, password);
    expect(titles(pc.vault), ['Doomed', 'Shared']);

    clock.advance();
    await phone.vault.updateItem(shared.id, VaultItemData(title: 'Shared (phone edit)'));
    await phone.vault.createItem(VaultItemData(title: 'Phone only'));
    await phone.vault.updateSettings((s) => s.copyWith(theme: AppTheme.light));
    clock.advance();
    await pc.vault.purgeItem(doomed.id);
    await pc.vault.createItem(VaultItemData(title: 'PC only'));

    final fromPc = await exported(pc.vault);
    final info = phone.vault.inspectVaultFile(fromPc);
    expect((info.sameVault, info.needsPassword, info.outdated), (true, false, false));
    final result = await phone.vault.importVaultFile(fromPc);
    expect((result.stats.added, result.stats.updated, result.stats.removed), (1, 0, 1));
    expect((result.sameVault, result.keysReplaced, result.addedOnly), (true, false, false));
    expect(titles(phone.vault), ['PC only', 'Phone only', 'Shared (phone edit)']);
    expect(phone.vault.state.settings.theme, AppTheme.light);

    final back = await pc.vault.importVaultFile(await exported(phone.vault));
    expect(back.stats.settingsChanged, isTrue);
    expect(titles(pc.vault), titles(phone.vault));
    expect(pc.vault.state.settings.theme, AppTheme.light);

    // Importing the first copy again changes nothing (the deletion sticks).
    final again = await pc.vault.importVaultFile(first);
    expect(again.stats.nothingChanged, isTrue);
    expect(titles(pc.vault), isNot(contains('Doomed')));
  });

  test(
    'adopts a password changed on another device; old copies only add missing entries',
    () async {
      final clock = Clock();
      final a = await device(clock: clock);
      await a.vault.createVault(password);
      await a.vault.createItem(VaultItemData(title: 'Mail'));
      final b = await device(clock: clock);
      final beforeChange = await exported(a.vault);
      await b.vault.openVaultFile(beforeChange, password);
      await b.vault.createItem(VaultItemData(title: 'Made on B'));
      final oldCopyOfB = await exported(b.vault);

      clock.advance();
      final recoveryKey = await a.vault.changePassword(
        currentPassword: password,
        newPassword: newPassword,
      );
      expect(recoveryKey, matches(RegExp(r'^([A-Z2-7]{4}-){7}[A-Z2-7]{4}$')));
      final fromA = await exported(a.vault);

      final info = b.vault.inspectVaultFile(fromA);
      expect((info.needsPassword, info.outdated), (true, false));
      await expectLater(b.vault.importVaultFile(fromA), throwsCode(ErrorCode.invalidPassword));
      final result = await b.vault.importVaultFile(fromA, password: newPassword);
      expect((result.keysReplaced, result.sameVault), (true, true));
      b.vault.lock();
      await expectLater(b.vault.unlock(password), throwsCode(ErrorCode.invalidPassword));
      await b.vault.unlock(newPassword);
      expect(titles(b.vault), ['Made on B', 'Mail']);

      final fromB = await exported(b.vault);
      expect(a.vault.inspectVaultFile(fromB).needsPassword, isFalse);
      await a.vault.importVaultFile(fromB);
      expect(titles(a.vault), ['Made on B', 'Mail']);

      // A copy made before the change is refused instead of silently merged...
      expect(a.vault.inspectVaultFile(beforeChange).outdated, isTrue);
      await expectLater(
        a.vault.importVaultFile(beforeChange, password: password),
        throwsCode(ErrorCode.outdatedVaultFile),
      );
      // ...but its missing entries can still be rescued with the password it had back then.
      final c = await device(clock: clock);
      await c.vault.openVaultFile(fromA, newPassword);
      await expectLater(
        c.vault.importVaultFile(oldCopyOfB, addOnlyIfOutdated: true),
        throwsCode(ErrorCode.invalidPassword),
      );
      final rescued = await c.vault.importVaultFile(
        oldCopyOfB,
        password: password,
        addOnlyIfOutdated: true,
      );
      expect((rescued.stats.added, rescued.addedOnly, rescued.keysReplaced), (1, true, false));
      expect(titles(c.vault), ['Made on B', 'Mail']);
      c.vault.lock();
      await c.vault.unlock(newPassword);
    },
  );

  test('keeps old passwords and recovery keys from reading or forging later copies', () async {
    final clock = Clock();
    final victim = await device(clock: clock);
    final oldRecoveryKey = await victim.vault.createVault(password);
    await victim.vault.createItem(VaultItemData(title: 'Bank', password: 'bank-secret'));
    final leaked = parseVaultFile(await exported(victim.vault));
    final oldKey = unwrapVaultKey(
      leaked.header.passwordSlot,
      await derivePasswordKey(password, leaked.header.salt, leaked.header.kdf),
      leaked.header.vaultId,
      KeySlot.password,
    );

    clock.advance();
    await victim.vault.changePassword(currentPassword: password, newPassword: newPassword);
    final later = parseVaultFile(await exported(victim.vault));
    expect(later.header.generation, leaked.header.generation + 1);
    expect(() => openVaultPayload(later, oldKey), throwsCode(ErrorCode.invalidVaultFile));

    final document = openVaultPayload(leaked, oldKey);
    VaultDocument forge(String notes) => document.copyWith(
      items: [
        for (final item in document.items)
          item.copyWith(
            updatedAt: '9999-01-01T00:00:00.000Z',
            data: item.data.copyWith(url: 'https://evil.example', notes: notes),
          ),
      ],
    );
    final forged = sealVaultFile(leaked.header, oldKey, forge('forged'));
    await expectLater(
      victim.vault.importVaultFile(forged),
      throwsCode(ErrorCode.outdatedVaultFile),
    );
    // Claiming a newer generation doesn't help: it can't list the current vault key.
    final newerForged = sealVaultFile(
      leaked.header.copyWith(generation: 99),
      oldKey,
      forge('forged'),
    );
    await expectLater(
      victim.vault.importVaultFile(newerForged),
      throwsCode(ErrorCode.invalidPassword),
    );
    final forgedResult = await victim.vault.importVaultFile(newerForged, password: password);
    expect(forgedResult.keysReplaced, isFalse);
    victim.vault.lock();
    await victim.vault.unlock(newPassword);
    final entry = victim.vault.state.items.single;
    clock.advance();
    await victim.vault.updateItem(entry.id, entry.data.copyWith(notes: 'fixed'));
    expect(victim.vault.state.items.single.data.notes, 'fixed');

    victim.vault.lock();
    await expectLater(
      victim.vault.recover(recoveryKey: oldRecoveryKey, newPassword: password),
      throwsCode(ErrorCode.invalidRecoveryKey),
    );
  });

  test('refuses tampered headers and files from newer app versions', () async {
    final d = await device();
    await d.vault.createVault(password);
    final text = await exported(d.vault);
    final json = jsonDecode(text) as Map<String, Object?>;

    final changed = {
      ...json,
      'kdf': {...(json['kdf'] as Map), 'memoryKiB': 32768},
    };
    final other = await device();
    await expectLater(
      other.vault.openVaultFile(jsonEncode(changed), password),
      throwsA(isA<PasswordBankException>()),
    );
    final weakened = {
      ...json,
      'kdf': {...(json['kdf'] as Map), 'memoryKiB': 8192},
    };
    await expectLater(
      other.vault.openVaultFile(jsonEncode(weakened), password),
      throwsCode(ErrorCode.weakKdf),
    );
    final swapped = {
      ...json,
      'keys': {...(json['keys'] as Map), 'recovery': (json['keys'] as Map)['password']},
    };
    await expectLater(
      other.vault.openVaultFile(jsonEncode(swapped), password),
      throwsCode(ErrorCode.invalidVaultFile),
    );
    expect(
      () => parseVaultFile(jsonEncode({...json, 'version': 3})),
      throwsCode(ErrorCode.unsupportedVaultVersion),
    );
    expect(
      () => parseVaultFile(jsonEncode({...json, 'extra': true})),
      throwsCode(ErrorCode.invalidVaultFile),
    );
    expect(
      () => parseVaultFile('{"format":"something-else"}'),
      throwsCode(ErrorCode.invalidVaultFile),
    );
    expect(() => parseVaultFile('not json'), throwsCode(ErrorCode.invalidVaultFile));
    expect(isVaultFile(text), isTrue);
  });

  test('never writes a vault file too large to be opened again', () async {
    final d = await device();
    await d.vault.createVault(password);
    final big = VaultItemData(
      title: 'big',
      notes: 'ü' * ItemLimits.notes,
      password: 'p' * ItemLimits.password,
    );
    await expectLater(() async {
      for (var i = 0; i < maxVaultItems; i++) {
        await d.vault.importItems([for (var k = 0; k < 200; k++) big.copyWith(title: 'big $i-$k')]);
      }
    }(), throwsCode(ErrorCode.vaultFileTooLarge));
    // What was saved before the limit still opens.
    final count = d.vault.state.items.length;
    d.vault.lock();
    await d.vault.unlock(password);
    expect(d.vault.state.items, hasLength(count));
  });

  test('never rolls credentials back, even if a device clock runs ahead', () async {
    final clock = Clock();
    final a = await device(clock: clock);
    await a.vault.createVault(password);
    final b = await device(clock: Clock(DateTime.utc(2027, 11, 15, 12)));
    await b.vault.openVaultFile(await exported(a.vault), password);
    await b.vault.changePassword(currentPassword: password, newPassword: newPassword);
    await b.vault.createItem(VaultItemData(title: 'From the future'));
    final fromB = await exported(b.vault);
    await a.vault.importVaultFile(fromB, password: newPassword);
    expect(a.vault.state.items.single.updatedAt, isoTimestamp(clock.now()));

    const third = 'a third distinct passphrase';
    await a.vault.changePassword(currentPassword: newPassword, newPassword: third);
    await expectLater(
      a.vault.importVaultFile(fromB, password: newPassword),
      throwsCode(ErrorCode.outdatedVaultFile),
    );
    a.vault.lock();
    await a.vault.unlock(third);
  });

  test('does not keep new keys when locked while changing the password', () async {
    final d = await device();
    await d.vault.createVault(password);
    final pending = d.vault.changePassword(currentPassword: password, newPassword: newPassword);
    d.vault.lock();
    await expectLater(pending, throwsCode(ErrorCode.vaultLocked));
    expect(d.vault.state.status, VaultStatus.locked);
    expect(d.vault.getBiometricUnlockSecret, throwsA(isA<PasswordBankException>()));
    await d.vault.unlock(password);
  });

  test('adds the entries of a different vault without touching its password or settings', () async {
    final mine = await device();
    await mine.vault.createVault(password);
    await mine.vault.createItem(VaultItemData(title: 'Mine'));
    final other = await device();
    await other.vault.createVault(newPassword);
    await other.vault.createItem(VaultItemData(title: 'Theirs'));
    await other.vault.updateSettings((s) => s.copyWith(theme: AppTheme.dark));
    final text = await exported(other.vault);

    final info = mine.vault.inspectVaultFile(text);
    expect((info.sameVault, info.needsPassword), (false, true));
    final result = await mine.vault.importVaultFile(text, password: newPassword);
    expect(
      (result.stats.added, result.sameVault, result.keysReplaced, result.addedOnly),
      (1, false, false, true),
    );
    expect(titles(mine.vault), ['Mine', 'Theirs']);
    expect(mine.vault.state.settings.theme, AppTheme.system);
    mine.vault.lock();
    await mine.vault.unlock(password);
  });

  test('resets a forgotten password with the recovery key, which is then replaced', () async {
    final d = await device();
    final recoveryKey = await d.vault.createVault(password);
    await d.vault.createItem(VaultItemData(title: 'Kept'));
    d.vault.lock();

    await expectLater(
      d.vault.recover(
        recoveryKey: 'AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA',
        newPassword: newPassword,
      ),
      throwsCode(ErrorCode.invalidRecoveryKey),
    );
    await expectLater(
      d.vault.recover(recoveryKey: recoveryKey, newPassword: 'weakpassword'),
      throwsCode(ErrorCode.weakPassword),
    );
    final next = await d.vault.recover(recoveryKey: recoveryKey, newPassword: newPassword);
    expect(next, isNot(recoveryKey));
    expect(titles(d.vault), ['Kept']);

    d.vault.lock();
    await d.vault.unlock(newPassword);
    d.vault.lock();
    await expectLater(
      d.vault.recover(recoveryKey: recoveryKey, newPassword: password),
      throwsCode(ErrorCode.invalidRecoveryKey),
    );

    final text = d.storage.values[VaultStorageKeys.file]!;
    final fresh = await device();
    await fresh.vault.recover(recoveryKey: next, newPassword: password, fileText: text);
    expect(titles(fresh.vault), ['Kept']);
  });

  test('rotates the recovery key only with the current password', () async {
    final d = await device();
    final first = await d.vault.createVault(password);
    await expectLater(
      d.vault.rotateRecoveryKey('not the password'),
      throwsCode(ErrorCode.invalidPassword),
    );
    final second = await d.vault.rotateRecoveryKey(password);
    d.vault.lock();
    await expectLater(
      d.vault.recover(recoveryKey: first, newPassword: newPassword),
      throwsCode(ErrorCode.invalidRecoveryKey),
    );
    await d.vault.recover(recoveryKey: second, newPassword: newPassword);
  });

  test('unlocks with the biometric secret until the password changes', () async {
    final d = await device();
    await d.vault.createVault(password);
    final secret = d.vault.getBiometricUnlockSecret();
    d.vault.lock();
    expect(d.vault.getBiometricUnlockSecret, throwsA(isA<PasswordBankException>()));
    await d.vault.unlockWithBiometricSecret(secret);
    expect(d.vault.state.status, VaultStatus.unlocked);

    await d.vault.changePassword(currentPassword: password, newPassword: newPassword);
    final renewed = d.vault.getBiometricUnlockSecret();
    expect(renewed, isNot(secret));
    d.vault.lock();
    await expectLater(
      d.vault.unlockWithBiometricSecret(secret),
      throwsCode(ErrorCode.invalidPassword),
    );
    await expectLater(
      d.vault.unlockWithBiometricSecret('garbage'),
      throwsCode(ErrorCode.invalidPassword),
    );
    await d.vault.unlockWithBiometricSecret(renewed);
  });

  test('does not unlock when locked while the key is being derived', () async {
    final d = await device();
    await d.vault.createVault(password);
    d.vault.lock();
    final pending = d.vault.unlock(password);
    d.vault.lock();
    await pending;
    expect(d.vault.state.status, VaultStatus.locked);
  });

  test('never writes over a vault file that changed behind its back', () async {
    final d = await device();
    await d.vault.createVault(password);
    final other = await device();
    await other.vault.createVault(newPassword);
    d.storage.values[VaultStorageKeys.file] = other.storage.values[VaultStorageKeys.file]!;
    await expectLater(
      d.vault.createItem(VaultItemData(title: 'x')),
      throwsCode(ErrorCode.vaultLocked),
    );
    expect(d.vault.state.status, VaultStatus.locked);
    expect(d.storage.values[VaultStorageKeys.file], other.storage.values[VaultStorageKeys.file]);
  });

  test('removes the vault from the device and sets an unreadable one aside', () async {
    final d = await device();
    await d.vault.createVault(password);
    await d.vault.updateSettings((s) => s.copyWith(language: AppLanguage.en));
    await d.vault.removeLocalVault();
    expect(d.vault.state.status, VaultStatus.empty);
    expect(d.vault.state.vaultId, isNull);
    expect(d.storage.values[VaultStorageKeys.file], isNull);
    // The language choice stays for the welcome screen.
    expect(d.vault.state.settings.language, AppLanguage.en);

    d.storage.values[VaultStorageKeys.file] = '{ definitely not a vault';
    final restarted = await device(storage: d.storage);
    expect(restarted.vault.state.status, VaultStatus.empty);
    expect(d.storage.values[VaultStorageKeys.corrupt], '{ definitely not a vault');
    await restarted.vault.removeLocalVault();
    expect(d.storage.values[VaultStorageKeys.corrupt], isNull);
  });

  test('settings chosen before creating a vault carry over into it', () async {
    final d = await device();
    await d.vault.updateSettings((s) => s.copyWith(language: AppLanguage.tr, theme: AppTheme.dark));
    await d.vault.createVault(password);
    expect(d.vault.state.settings.language, AppLanguage.tr);
    expect(d.vault.state.settings.theme, AppTheme.dark);
    d.vault.lock();
    await expectLater(d.vault.updateSettings((s) => s), throwsCode(ErrorCode.vaultLocked));
  });

  test('keeps templates and categories, also across devices', () async {
    final clock = Clock();
    final pc = await device(clock: clock);
    await pc.vault.createVault(password);
    final social = await pc.vault.createCategory('  Social ', color: '#be123c');
    expect((social.name, social.color), ('Social', '#BE123C'));
    await expectLater(pc.vault.createCategory('   '), throwsCode(ErrorCode.validation));
    await expectLater(pc.vault.createCategory('x', color: 'red'), throwsCode(ErrorCode.validation));
    final license = await pc.vault.createItem(
      VaultItemData(
        type: ItemTypes.license,
        title: 'Photo Editor Pro',
        fields: {'licenseKey': 'SECRET-KEY-1234', 'licensedTo': 'Engin Y', 'version': '7'},
      ),
    );
    await pc.vault.createItem(
      VaultItemData(title: 'Instagram', username: 'engin', categoryId: social.id),
    );
    expect(pc.vault.state.categories.single.name, 'Social');

    // Search sees descriptive fields but never secrets.
    expect(searchItems(pc.vault.state.items, 'engin y').single.id, license.id);
    expect(searchItems(pc.vault.state.items, 'SECRET-KEY'), isEmpty);

    final phone = await device(clock: clock);
    await phone.vault.openVaultFile(await exported(pc.vault), password);
    expect(phone.vault.state.categories.single.id, social.id);
    final restored = phone.vault.getItem(license.id)!;
    expect(
      (restored.data.type, restored.data.field('licenseKey')),
      (ItemTypes.license, 'SECRET-KEY-1234'),
    );

    clock.advance();
    final work = await phone.vault.createCategory('Work');
    await phone.vault.updateCategory(social.id, name: 'Sosyal', color: null);
    clock.advance();
    await pc.vault.importVaultFile(await exported(phone.vault));
    expect([for (final c in pc.vault.state.categories) c.name], ['Sosyal', 'Work']);

    clock.advance();
    await pc.vault.deleteCategory(work.id);
    await phone.vault.importVaultFile(await exported(pc.vault));
    expect([for (final c in phone.vault.state.categories) c.name], ['Sosyal']);
    await expectLater(phone.vault.deleteCategory(work.id), throwsCode(ErrorCode.notFound));
  });

  test('validates template fields', () async {
    final d = await device();
    await d.vault.createVault(password);
    await expectLater(
      d.vault.createItem(
        VaultItemData(type: ItemTypes.card, title: 'Card', fields: {'cvv': '1' * 11}),
      ),
      throwsCode(ErrorCode.validation),
    );
    await expectLater(
      d.vault.createItem(VaultItemData(type: 'Bad Type', title: 'x')),
      throwsCode(ErrorCode.validation),
    );
    await expectLater(
      d.vault.createItem(VaultItemData(title: 'x', fields: {'bad key': 'v'})),
      throwsCode(ErrorCode.validation),
    );
    // Empty fields are dropped, so they don't count as changes.
    final note = await d.vault.createItem(
      VaultItemData(type: ItemTypes.note, title: 'Note', notes: 'text', fields: {'x': ''}),
    );
    expect(note.data.fields, isEmpty);
    // A type from a newer app version survives untouched.
    final future = await d.vault.createItem(
      VaultItemData(type: 'passport', title: 'Passport', fields: {'number': 'U123'}),
    );
    d.vault.lock();
    await d.vault.unlock(password);
    expect(d.vault.getItem(future.id)!.data.field('number'), 'U123');
  });
}
