// Renders the main screens to PNG files for a visual review (not a regular test):
//   PB_SCREENSHOTS=<folder> flutter test test/screenshots_test.dart
// Windows only (uses the system fonts).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:password_bank/app/app.dart';
import 'package:password_bank/app/controller.dart';
import 'package:password_bank/platform/device_prefs.dart';
import 'package:password_bank_core/password_bank_core.dart';

final _out = Platform.environment['PB_SCREENSHOTS'];
const _fastKdf = KdfParams(memoryKiB: KdfLimits.minMemoryKiB, iterations: 2, parallelism: 1);
final _boundary = GlobalKey();

Future<void> _loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    loader.addFont(Future.value(ByteData.sublistView(File(file).readAsBytesSync())));
  }
  await loader.load();
}

Future<void> _fonts() async {
  const windows = r'C:\Windows\Fonts';
  await _loadFont('Varela Round', ['assets/fonts/VarelaRound-Regular.ttf']);
  await _loadFont('Rubik', ['assets/fonts/Rubik.ttf']);
  await _loadFont('Nunito', ['assets/fonts/Nunito.ttf']);
  await _loadFont('Quicksand', ['assets/fonts/Quicksand.ttf']);
  await _loadFont('Comfortaa', ['assets/fonts/Comfortaa.ttf']);
  await _loadFont('Poppins', [
    'assets/fonts/Poppins-Regular.ttf',
    'assets/fonts/Poppins-Medium.ttf',
    'assets/fonts/Poppins-SemiBold.ttf',
    'assets/fonts/Poppins-Bold.ttf',
  ]);
  await _loadFont('Segoe UI', [r'C:\Windows\Fonts\segoeui.ttf', r'C:\Windows\Fonts\segoeuib.ttf']);
  await _loadFont('Consolas', ['$windows\\consola.ttf']);
  final flutterRoot = File(Platform.resolvedExecutable)
      .parent
      .parent
      .parent
      .parent
      .parent
      .parent
      .path;
  await _loadFont('MaterialIcons', [
    '$flutterRoot\\bin\\cache\\artifacts\\material_fonts\\MaterialIcons-Regular.otf',
  ]);
}

/// A fixed number of frames (pumpAndSettle never ends while a TOTP code counts down).
Future<void> _pump(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  await _pump(tester);
  // Written by `flutter test --update-goldens` (test/goldens is not committed).
  await expectLater(find.byKey(_boundary), matchesGoldenFile('goldens/$name.png'));
}

Future<AppController> _app(
  WidgetTester tester,
  Size size, {
  bool withVault = true,
  AppTheme theme = AppTheme.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final folder = await tester.runAsync(() => Directory.systemTemp.createTemp('pb-shots'));
  // Created inside runAsync: its internal futures must belong to the real zone.
  late final LocalVault vault;
  await tester.runAsync(() async {
    vault = LocalVault(
      storage: MemoryStorage(),
      kdf: _fastKdf,
      now: () => DateTime.utc(2026, 11, 15, 10, 30),
    );
    await vault.init();
    await vault.updateSettings((s) => s.copyWith(language: AppLanguage.tr, theme: theme));
    if (!withVault) return;
    await vault.createVault('correct horse battery staple');
    await vault.confirmRecoveryKey();
    await vault.importItems([
      VaultItemData(
        title: 'GitHub',
        username: 'engin@example.com',
        password: 'Xk9!mQ2#pL7vZr4t',
        url: 'https://github.com',
        totp: 'JBSWY3DPEHPK3PXP',
        favorite: true,
      ),
      VaultItemData(
        title: 'Ziraat Bankası',
        username: '12345678901',
        password: 'b4nk-Şifre-2026',
        url: 'https://www.ziraatbank.com.tr',
      ),
      VaultItemData(
        title: 'Gmail',
        username: 'ayse@example.com',
        password: 'correct-horse-battery',
        url: 'https://mail.google.com',
        favorite: true,
      ),
      VaultItemData(
        title: 'Çiçeksepeti',
        username: 'engin',
        password: 'qwerty123',
        url: 'ciceksepeti.com',
      ),
      VaultItemData(
        title: 'İş VPN',
        username: 'ayilmaz',
        password: 'V9#r!t2Lq',
        notes: 'Sunucu: vpn.example.com\nKullanım: yalnızca ofis dışından.',
      ),
      VaultItemData(
        title: 'Netflix',
        username: 'aile@example.com',
        password: 'netflix2024',
        url: 'https://netflix.com',
      ),
    ]);
    final social = await vault.createCategory('Sosyal', color: '#BE123C');
    final work = await vault.createCategory('İş', color: '#0F766E');
    final insta = await vault.createItem(
      VaultItemData(
        title: 'Instagram',
        username: 'ayse.yilmaz',
        password: 'insta-2026!',
        url: 'instagram.com',
        categoryId: social.id,
      ),
    );
    await vault.createItem(
      VaultItemData(
        type: ItemTypes.license,
        title: 'Photo Editor Pro',
        fields: {
          'licenseKey': 'PEP7-XK2M-9QRT-44LA',
          'licensedTo': 'Ayşe Yılmaz',
          'version': '7.2',
          'purchaseDate': '12.03.2025',
          'url': 'https://example.com/download',
        },
        categoryId: work.id,
      ),
    );
    await vault.createItem(
      VaultItemData(
        type: ItemTypes.card,
        title: 'Maaş kartı',
        fields: {
          'cardholder': 'AYSE YILMAZ',
          'number': '4111 1111 1111 1234',
          'expiry': '08/29',
          'cvv': '123',
          'bank': 'Ziraat',
        },
      ),
    );
    await vault.createItem(
      VaultItemData(
        type: ItemTypes.wifi,
        title: 'Ev Wi-Fi',
        fields: {'ssid': 'EvAgi_5G', 'password': 'uzun-wifi-sifresi', 'security': 'WPA3'},
      ),
    );
    insta.toString();
    final old = await vault.createItem(
      VaultItemData(title: 'Eski forum hesabı', username: 'eski_uye'),
    );
    await vault.trashItem(old.id);
  });
  final controller = AppController(
    vault: vault,
    prefsStore: DevicePrefsStore(folder!),
    prefs: const DevicePrefs(),
    argon2Ok: true,
  );
  await tester.pumpWidget(
    RepaintBoundary(
      key: _boundary,
      child: PasswordBankApp(controller: controller),
    ),
  );
  await _pump(tester);
  return controller;
}

void main() {
  if (_out == null || !Platform.isWindows) return;
  setUpAll(() async {
    await _fonts();
  });

  testWidgets(
    'welcome and create',
    timeout: const Timeout(Duration(minutes: 3)),
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (tester) async {
      final controller = await _app(tester, const Size(1180, 760), withVault: false);
      await _shot(tester, '01-welcome');
      await tester.tap(find.text('Yeni kasa oluştur'));
      await _pump(tester);
      await tester.enterText(find.byType(TextField).first, 'Galatasaray1905');
      await _shot(tester, '02-create-weak');
      await tester.enterText(find.byType(TextField).first, 'mor traktör sessizce fısıldıyor');
      await _shot(tester, '03-create-strong');
      controller.lock();
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'home, detail, editor, generator, trash, settings',
    timeout: const Timeout(Duration(minutes: 3)),
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (tester) async {
      final controller = await _app(tester, const Size(1180, 760));
      await _shot(tester, '04-home');
      await tester.enterText(find.byType(TextField).first, 'photo');
      await _pump(tester);
      await tester.tap(find.text('Photo Editor Pro').first);
      await _shot(tester, '05b-license');
      await tester.enterText(find.byType(TextField).first, '');
      await tester.tap(find.textContaining('Sosyal ('));
      await _shot(tester, '05c-category-tab');
      await tester.tap(find.textContaining('Tümü ('));
      await _pump(tester);
      await tester.tap(find.text('Yeni kayıt').first);
      await _shot(tester, '05d-template-chooser');
      await tester.tap(find.text('Banka kartı').first);
      await _shot(tester, '05e-card-editor');
      await tester.tap(find.text('Vazgeç'));
      await _pump(tester);
      await tester.tap(find.text('GitHub').first);
      await _shot(tester, '05-detail');
      await tester.tap(find.byTooltip('Düzenle'));
      await _shot(tester, '06-editor');
      await tester.tap(find.text('Vazgeç'));
      await _pump(tester);
      await tester.tap(find.text('Şifre üretici'));
      await _shot(tester, '07-generator');
      await tester.tap(find.text('Çöp kutusu'));
      await _shot(tester, '08-trash');
      await tester.tap(find.text('Ayarlar'));
      await _shot(tester, '09-settings');
      await tester.tap(find.byTooltip('Özel renk').first);
      await _pump(tester);
      await tester.enterText(find.widgetWithText(TextField, 'HEX kodu'), '#E8590C');
      await _shot(tester, '09b-color-picker');
      await tester.tap(find.text('Uygula'));
      await _shot(tester, '09c-custom-accent');
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -700));
      await _shot(tester, '10-settings-data');
      controller.lock();
      await _shot(tester, '11-locked');
      controller.lock();
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'dark and narrow',
    timeout: const Timeout(Duration(minutes: 3)),
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (tester) async {
      final controller = await _app(tester, const Size(400, 820), theme: AppTheme.dark);
      await _shot(tester, '12-narrow-dark');
      await tester.tap(find.text('Gmail'));
      await _shot(tester, '13-narrow-detail');
      controller.lock();
      await _pump(tester);
      controller.lock();
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'typeface choices',
    timeout: const Timeout(Duration(minutes: 3)),
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (tester) async {
      tester.view.physicalSize = const Size(1100, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const families = {
        'Varela Round': 'Varela Round',
        'Rubik': 'Rubik',
        'Nunito': 'Nunito',
        'Quicksand': 'Quicksand',
        'Comfortaa': 'Comfortaa',
        'Poppins': 'Poppins',
        'Sistem (Segoe UI)': 'Segoe UI',
      };
      await tester.pumpWidget(
        RepaintBoundary(
          key: _boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  for (final MapEntry(key: name, value: family) in families.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: TextStyle(fontFamily: family, fontSize: 13, color: Colors.grey),
                          ),
                          Text(
                            'Kasa · Şifre üretici · Çöp kutusu',
                            style: TextStyle(
                              fontFamily: family,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Kullanıcı adı / e-posta: ayse@example.com — Başlık, kullanıcı, site veya notlarda ara',
                            style: TextStyle(fontFamily: family, fontSize: 15),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await _shot(tester, '00-typefaces');
    },
  );
}
