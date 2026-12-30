import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:password_bank/app/app.dart';
import 'package:password_bank/app/controller.dart';
import 'package:password_bank/platform/device_prefs.dart';
import 'package:password_bank/ui/home.dart';
import 'package:password_bank_core/password_bank_core.dart';

const _password = 'correct horse battery staple';
const _fastKdf = KdfParams(memoryKiB: KdfLimits.minMemoryKiB, iterations: 2, parallelism: 1);

/// Lets background work (Argon2id runs on another isolate) finish, then redraws.
Future<void> settle(WidgetTester tester, [int milliseconds = 1500]) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: milliseconds)));
  await tester.pumpAndSettle();
}

Future<AppController> start(WidgetTester tester, {Size size = const Size(1400, 900)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final folder = await tester.runAsync(() => Directory.systemTemp.createTemp('pb-test'));
  final vault = LocalVault(storage: MemoryStorage(), kdf: _fastKdf);
  await tester.runAsync(vault.init);
  final controller = AppController(
    vault: vault,
    prefsStore: DevicePrefsStore(folder!),
    prefs: const DevicePrefs(),
    argon2Ok: true,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(PasswordBankApp(controller: controller));
  await tester.pumpAndSettle();
  return controller;
}

/// A new vault with a confirmed recovery key, created without the UI.
Future<void> createUnlockedVault(WidgetTester tester, AppController controller) async {
  final created = controller.vault.createVault(_password);
  await settle(tester);
  await created;
  final confirmed = controller.vault.confirmRecoveryKey();
  await tester.pumpAndSettle();
  await confirmed;
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, size) in [('wide', const Size(1400, 900)), ('narrow', const Size(420, 860))]) {
    testWidgets('create a vault, confirm the recovery key, add an entry, lock and unlock ($name)', (
      tester,
    ) async {
      final controller = await start(tester, size: size);
      expect(find.text('Create a new vault'), findsOneWidget);

      await tester.tap(find.text('Create a new vault'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'short');
      await tester.enterText(fields.at(1), 'short');
      await tester.tap(find.widgetWithText(FilledButton, 'Create a new vault'));
      await tester.pumpAndSettle();
      expect(controller.state.status, VaultStatus.empty, reason: 'weak passwords are refused');
      expect(find.textContaining('not strong enough'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5)); // let the message disappear
      await tester.pumpAndSettle();

      await tester.enterText(fields.at(0), _password);
      await tester.enterText(fields.at(1), _password);
      await tester.tap(find.widgetWithText(FilledButton, 'Create a new vault'));
      await settle(tester);
      expect(find.text('Save your recovery key'), findsOneWidget);
      final continueButton = find.widgetWithText(FilledButton, 'Continue');
      expect(
        tester.widget<FilledButton>(continueButton).onPressed,
        isNull,
        reason: 'must confirm first',
      );

      await tester.ensureVisible(find.byType(Checkbox));
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.ensureVisible(continueButton);
      await tester.tap(continueButton);
      await settle(tester, 300);
      expect(controller.state.recoveryKeyConfirmed, isTrue);
      expect(find.text('Your vault is empty'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'New entry').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      final editor = find.descendant(of: find.byType(ItemEditor), matching: find.byType(TextField));
      await tester.enterText(editor.at(0), 'GitHub');
      await tester.enterText(editor.at(1), 'engin');
      await tester.enterText(editor.at(2), 'Xk9!mQ2#pL7vZr4t');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await settle(tester, 300);
      expect(controller.state.items.single.data.title, 'GitHub');
      expect(find.text('GitHub'), findsWidgets);

      controller.lock();
      await tester.pumpAndSettle();
      expect(find.text('Vault locked'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'wrong password');
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
      await settle(tester);
      expect(find.text('Wrong password.'), findsOneWidget);
      expect(controller.state.status, VaultStatus.locked);

      await tester.enterText(find.byType(TextField), _password);
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
      await settle(tester);
      expect(controller.state.status, VaultStatus.unlocked);
      expect(find.text('GitHub'), findsWidgets);
      controller.lock();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('switches to Turkish and keeps the choice in the vault settings', (tester) async {
    final controller = await start(tester);
    await tester.tap(find.text('System language'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Türkçe').last);
    await settle(tester, 200);
    expect(find.text('Yeni kasa oluştur'), findsOneWidget);
    expect(controller.settings.language, AppLanguage.tr);
  });

  testWidgets('creates a category, a license entry in it, and shows it in the category tab', (
    tester,
  ) async {
    final controller = await start(tester);
    await createUnlockedVault(tester, controller);
    expect(controller.state.status, VaultStatus.unlocked);
    expect(find.text('Your vault is empty'), findsOneWidget);

    await tester.tap(find.widgetWithText(ActionChip, 'New category'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    await tester.enterText(find.descendant(of: dialog, matching: find.byType(TextField)), 'Social');
    await tester.pump();
    await tester.tap(
      find.descendant(of: dialog, matching: find.widgetWithText(FilledButton, 'Save')),
    );
    await settle(tester, 300);
    expect(controller.state.categories.single.name, 'Social');
    expect(find.text('Social (0)'), findsOneWidget);

    // In the category tab a new entry starts in that category; pick the license template.
    await tester.tap(find.widgetWithText(FilledButton, 'New entry').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('License key').first);
    await tester.pumpAndSettle();
    final editor = find.descendant(of: find.byType(ItemEditor), matching: find.byType(TextField));
    await tester.enterText(editor.at(0), 'Photo Editor Pro');
    await tester.enterText(editor.at(1), 'ABCD-1234-EFGH');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester, 300);

    final item = controller.state.items.single;
    expect(item.data.type, ItemTypes.license);
    expect(item.data.field('licenseKey'), 'ABCD-1234-EFGH');
    expect(item.data.categoryId, controller.state.categories.single.id);
    expect(find.text('Social (1)'), findsOneWidget);
    expect(find.text('Licenses (1)'), findsOneWidget);
    controller.lock();
    await tester.pumpAndSettle();
  });

  testWidgets('picks a custom accent color by hex code', (tester) async {
    final controller = await start(tester);
    await createUnlockedVault(tester, controller);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Custom color'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Hex code'), '#12ab9');
    await tester.pump();
    expect(find.textContaining('#RRGGBB'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Hex code'), '12AB9F');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await settle(tester, 300);
    expect(controller.settings.accent, '#12AB9F');
    controller.lock();
    await tester.pumpAndSettle();
  });
}
