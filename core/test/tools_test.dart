import 'dart:convert';
import 'dart:typed_data';

import 'package:password_bank_core/password_bank_core.dart';
import 'package:password_bank_core/src/vault/merge.dart';
import 'package:password_bank_core/src/vault/vault_file.dart';
import 'package:test/test.dart';

import 'crypto_test.dart' show throwsCode;

VaultItem item(String id, String title, String updatedAt, {String? deletedAt, String notes = ''}) =>
    VaultItem(
      id: id,
      createdAt: '2026-01-01T00:00:00.000Z',
      updatedAt: updatedAt,
      deletedAt: deletedAt,
      data: VaultItemData(title: title, notes: notes),
    );

VaultDocument doc(
  List<VaultItem> items, [
  List<Tombstone> tombstones = const [],
  VaultSettings settings = const VaultSettings(),
]) => VaultDocument(
  items: items,
  tombstones: tombstones,
  keyHistory: const [],
  settings: settings,
  recoveryKeyConfirmed: true,
  savedAt: '2026-01-01T00:00:00.000Z',
);

const idA = '00000000-0000-4000-8000-00000000000a';
const idB = '00000000-0000-4000-8000-00000000000b';

void main() {
  group('generatePassword', () {
    test('respects length and includes each selected class', () {
      for (var i = 0; i < 200; i++) {
        final value = generatePassword(const GeneratorOptions(length: 8));
        expect(value, hasLength(8));
        expect(value, matches(RegExp('[a-z]')));
        expect(value, matches(RegExp('[A-Z]')));
        expect(value, matches(RegExp(r'\d')));
        expect(value, matches(RegExp('[^A-Za-z0-9]')));
      }
    });

    test('honours disabled classes and the ambiguous-character option', () {
      for (var i = 0; i < 100; i++) {
        final digits = generatePassword(
          const GeneratorOptions(
            length: 32,
            lowercase: false,
            uppercase: false,
            symbols: false,
            excludeAmbiguous: true,
          ),
        );
        expect(digits, matches(RegExp(r'^[2-9]{32}$')));
      }
    });

    test('clamps the length and falls back to lower case', () {
      expect(generatePassword(const GeneratorOptions(length: 1)), hasLength(4));
      expect(generatePassword(const GeneratorOptions(length: 1000)), hasLength(128));
      expect(
        generatePassword(
          const GeneratorOptions(lowercase: false, uppercase: false, digits: false, symbols: false),
        ),
        matches(RegExp(r'^[a-z]+$')),
      );
    });
  });

  group('estimatePasswordStrength', () {
    test('scores common and trivial passwords as very weak', () {
      for (final weak in [
        '123456',
        'password',
        'P@ssw0rd',
        'Galatasaray1905',
        'qwerty123',
        'aaaaaaaaaaaa',
        'Şifre12345',
        'fenerbahçe1907',
      ]) {
        expect(estimatePasswordStrength(weak).score, lessThanOrEqualTo(1), reason: weak);
      }
      // Fix: the "very common password" warning never appeared before.
      expect(estimatePasswordStrength('password').warnings, contains(StrengthWarning.common));
      expect(estimatePasswordStrength('abcdefgh').warnings, contains(StrengthWarning.sequence));
      expect(estimatePasswordStrength('qwertyuiopasdf').warnings, contains(StrengthWarning.common));
      expect(estimatePasswordStrength('zaq1xsw2cde3').score, lessThanOrEqualTo(2));
      expect(estimatePasswordStrength('abcabcabcabc').warnings, contains(StrengthWarning.repeated));
      expect(estimatePasswordStrength('15.07.1994').warnings, contains(StrengthWarning.date));
      expect(
        estimatePasswordStrength('istanbulist').warnings,
        contains(StrengthWarning.dictionaryWord),
      );
    });

    test('scores long random passwords and passphrases as strong', () {
      for (var i = 0; i < 20; i++) {
        expect(
          estimatePasswordStrength(generatePassword(const GeneratorOptions(length: 24))).score,
          4,
        );
      }
      expect(
        estimatePasswordStrength('correct-Horse-battery-staple-42').score,
        greaterThanOrEqualTo(3),
      );
      expect(estimatePasswordStrength('violet tractor whispers loudly').score, 4);
    });

    test('penalizes personal information and short passwords', () {
      final personal = estimatePasswordStrength(
        'engincan2024!',
        personalInputs: ['engincan@example.com'],
      );
      expect(personal.warnings, contains(StrengthWarning.containsPersonalInfo));
      expect(estimatePasswordStrength('Ab1!').warnings, contains(StrengthWarning.tooShort));
      expect(estimatePasswordStrength('').score, 0);
      expect(estimatePasswordStrength('x' * 2000).score, lessThanOrEqualTo(1));
    });

    test('accepts strong master passwords only', () {
      expect(isAcceptableMasterPassword('correct horse battery staple'), isTrue);
      expect(isAcceptableMasterPassword('Galatasaray1905!'), isFalse);
      expect(isAcceptableMasterPassword('Xk9#mQ2!'), isFalse);
    });
  });

  group('totp', () {
    // RFC 6238 Appendix B.
    final sha1Secret = utf8.encode('12345678901234567890');
    final sha256Secret = utf8.encode('12345678901234567890123456789012');
    final sha512Secret = utf8.encode(
      '1234567890123456789012345678901234567890123456789012345678901234',
    );
    const vectors = [
      (59, '94287082', '46119246', '90693936'),
      (1111111109, '07081804', '68084774', '25091201'),
      (1111111111, '14050471', '67062674', '99943326'),
      (1234567890, '89005924', '91819424', '93441116'),
      (2000000000, '69279037', '90698825', '38618901'),
      (20000000000, '65353130', '77737706', '47863826'),
    ];

    test('matches RFC 6238 vectors', () {
      for (final (time, sha1Code, sha256Code, sha512Code) in vectors) {
        String at(List<int> secret, TotpAlgorithm algorithm) => generateTotp(
          TotpConfig(secret: Uint8List.fromList(secret), algorithm: algorithm, digits: 8),
          DateTime.fromMillisecondsSinceEpoch(time * 1000, isUtc: true),
        ).code;
        expect(at(sha1Secret, TotpAlgorithm.sha1), sha1Code);
        expect(at(sha256Secret, TotpAlgorithm.sha256), sha256Code);
        expect(at(sha512Secret, TotpAlgorithm.sha512), sha512Code);
      }
    });

    test('matches RFC 4226 HOTP vectors', () {
      const expected = ['755224', '287082', '359152', '969429', '338314', '254676'];
      for (var counter = 0; counter < expected.length; counter++) {
        expect(generateHotp(sha1Secret, counter), expected[counter]);
      }
    });

    test('parses otpauth links and bare secrets', () {
      final config = parseTotp(
        'otpauth://totp/GitHub:engin%40example.com?secret=JBSWY3DPEHPK3PXP&issuer=GitHub&digits=6&period=30',
      );
      expect(
        (config.issuer, config.account, config.digits, config.period),
        ('GitHub', 'engin@example.com', 6, 30),
      );
      expect(parseTotp('jbsw y3dp ehpk 3pxp').algorithm, TotpAlgorithm.sha1);
      expect(
        parseTotp('otpauth://totp/X?secret=JBSWY3DPEHPK3PXP&algorithm=SHA256').algorithm,
        TotpAlgorithm.sha256,
      );
      expect(isValidTotp('otpauth://hotp/x?secret=JBSWY3DPEHPK3PXP'), isFalse);
      expect(isValidTotp('otpauth://totp/x?secret=JBSWY3DPEHPK3PXP&digits=12'), isFalse);
      expect(isValidTotp('???'), isFalse);
      expect(() => parseTotp(''), throwsCode(ErrorCode.invalidTotp));
    });

    test('reports remaining seconds and formats codes', () {
      final code = generateTotp(
        parseTotp('JBSWY3DPEHPK3PXP'),
        DateTime.fromMillisecondsSinceEpoch(45000),
      );
      expect(code.remainingSeconds, 15);
      expect(formatTotpCode('123456'), '123 456');
      expect(formatTotpCode('1234567'), '1234 567');
    });
  });

  group('csv', () {
    test('parses quotes, escaped quotes, embedded newlines, CRLF and BOM', () {
      const text = '﻿a,b,c\r\n"x, y","say ""hi""","multi\nline"\n\nlast,,\n';
      expect(parseCsv(text), [
        ['a', 'b', 'c'],
        ['x, y', 'say "hi"', 'multi\nline'],
        ['last', '', ''],
      ]);
      expect(parseCsv('a,b\n"",x'), [
        ['a', 'b'],
        ['', 'x'],
      ]);
    });

    test('round-trips through stringifyCsv', () {
      const rows = [
        ['title', 'password'],
        ['Bank, "main"', ' spaced '],
        ['multi\r\nline', 'plain'],
      ];
      expect(parseCsv(stringifyCsv(rows)), rows);
    });
  });

  group('import and export', () {
    test('exports secrets unchanged and guards descriptive columns against formulas', () {
      final items = [
        VaultItemData(
          title: '=HYPERLINK("x")',
          username: '@me',
          password: '-Starts+With=Dash',
          totp: '=ABC',
          notes: '+1',
        ),
      ];
      final csv = exportToCsv(items);
      final row = parseCsv(csv)[1];
      expect(row[0], "'=HYPERLINK(\"x\")");
      expect(row[2], '-Starts+With=Dash'); // fix: used to become '-Starts… with a leading quote
      expect(row[5], '=ABC');
      final back = importFromCsv(csv);
      expect(back.format, ImportFormat.passwordBank);
      expect(back.items.single, items.single);
      // A real password that starts with an apostrophe and an equals sign survives the round trip.
      final tricky = importFromCsv(exportToCsv([VaultItemData(title: 't', password: "'=x")]));
      expect(tricky.items.single.password, "'=x");
    });

    test('round-trips every entry type with its category', () {
      final license = VaultItemData(
        type: ItemTypes.license,
        title: 'JetBrains',
        notes: 'work laptop',
        fields: {'licenseKey': 'ABCD-1234-=X', 'licensedTo': 'Engin', 'expiryDate': '2027-01-01'},
        categoryId: '00000000-0000-4000-8000-0000000000c1',
      ).validated();
      final card = VaultItemData(
        type: ItemTypes.card,
        title: 'Bank card',
        fields: {'number': '4111111111111111', 'cvv': '123'},
      ).validated();
      final csv = exportToCsv([license, card], categoryNames: {license.categoryId!: 'Work'});
      final back = importFromCsv(csv);
      expect(back.items[0].type, ItemTypes.license);
      expect(back.items[0].fields, license.fields);
      expect(back.items[1].fields, card.fields);
      expect(back.categories, ['Work', null]);
    });

    test('reads Bitwarden, Chrome, the legacy app and Turkish headers', () {
      final bitwarden = importFromCsv(
        'folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n'
        'Social,1,login,GitHub,,,0,https://github.com,engin,pw1,JBSWY3DPEHPK3PXP\n'
        ',,note,Secret note,text,,0,,,,\n'
        ',,card,Visa,,,0,,,,\n',
      );
      expect(bitwarden.format, ImportFormat.bitwarden);
      expect((bitwarden.items.length, bitwarden.skipped), (2, 1));
      expect((bitwarden.items[0].title, bitwarden.items[0].favorite), ('GitHub', true));
      expect(bitwarden.categories, ['Social', null]);
      expect((bitwarden.items[1].type, bitwarden.items[1].notes), (ItemTypes.note, 'text'));
      final chrome = importFromCsv(
        'name,url,username,password,note\n,https://www.example.com/login,me,pw,\n',
      );
      expect(chrome.format, ImportFormat.chrome);
      expect(chrome.items.single.title, 'example.com');
      final legacy = importFromCsv('Description,Email,Pass\nBanka,me@x.com,pw\n');
      expect(legacy.format, ImportFormat.legacy);
      final turkish = importFromCsv('Başlık,Kullanıcı adı,Şifre\nBanka,ben,123\n');
      expect((turkish.items.single.title, turkish.items.single.username), ('Banka', 'ben'));
      final untitled = importFromCsv('password\nsecret\n', untitled: 'İçe aktarılan');
      expect(untitled.items.single.title, 'İçe aktarılan');
      expect(() => importFromCsv('title,user\nx,y\n'), throwsCode(ErrorCode.invalidImport));
      expect(() => importFromCsv(''), throwsCode(ErrorCode.invalidImport));
    });
  });

  group('search and sorting', () {
    test('finds Turkish text without diacritics or case', () {
      final entry = item(idA, 'Şifre İSTANBUL Ağ', '2026-01-01T00:00:00.000Z', notes: 'Çok gizli');
      for (final query in ['sifre', 'istanbul', 'ag', 'cok gizli', 'İstanbul şİfre']) {
        expect(itemMatchesQuery(entry, query), isTrue, reason: query);
      }
      expect(itemMatchesQuery(entry, 'ankara'), isFalse);
    });

    test('sorts favorites first, then by the Turkish alphabet', () {
      final titles = [
        'Zeytin',
        'çanta',
        'Cam',
        'ılık',
        'İnci',
        'Hava',
        'Şeker',
        'Su',
        'öykü',
        'Oda',
      ];
      final items = [
        for (var i = 0; i < titles.length; i++)
          item(
            '00000000-0000-4000-8000-${'$i'.padLeft(12, '0')}',
            titles[i],
            '2026-01-01T00:00:00.000Z',
          ),
      ];
      expect(
        [for (final i in sortItems(items, 'tr')) i.data.title],
        ['Cam', 'çanta', 'Hava', 'ılık', 'İnci', 'Oda', 'öykü', 'Su', 'Şeker', 'Zeytin'],
      );
      final favorite = items.first.copyWith(data: items.first.data.copyWith(favorite: true));
      expect(sortItems([...items.skip(1), favorite], 'en').first.data.title, 'Zeytin');
    });
  });

  group('merge', () {
    test('is symmetric: both devices reach the same result', () {
      final local = doc([
        item(idA, 'mine', '2026-01-02T00:00:00.000Z'),
        item(idB, 'b', '2026-01-01T00:00:00.000Z'),
      ]);
      final incoming = doc(
        [item(idA, 'theirs', '2026-01-02T00:00:00.000Z')],
        [const Tombstone(idB, '2026-01-03T00:00:00.000Z')],
      );
      final one = mergeVaults(local, incoming);
      final two = mergeVaults(incoming, local);
      expect(one.items, two.items);
      expect(one.items.single.id, idA);
      expect(one.stats.removed, 1);
    });

    test('an edit made after a deletion elsewhere survives', () {
      final local = doc([item(idA, 'edited later', '2026-01-05T00:00:00.000Z')]);
      final incoming = doc([], [const Tombstone(idA, '2026-01-04T00:00:00.000Z')]);
      expect(mergeVaults(local, incoming).items.single.data.title, 'edited later');
    });

    test('pulls future timestamps back to now', () {
      final now = DateTime.utc(2026, 11, 15);
      final clamped = clampFutureTimestamps(
        doc(
          [item(idA, 'a', '2099-01-01T00:00:00.000Z')],
          [const Tombstone(idB, '2099-01-01T00:00:00.000Z')],
          const VaultSettings(updatedAt: '2099-01-01T00:00:00.000Z'),
        ),
        now,
      );
      expect(clamped.items.single.updatedAt, isoTimestamp(now));
      expect(clamped.tombstones.single.purgedAt, isoTimestamp(now));
      expect(clamped.settings.updatedAt, isoTimestamp(now));
    });

    test('newer settings win; add-only merges never change settings', () {
      final local = doc(
        [],
        [],
        const VaultSettings(theme: AppTheme.dark, updatedAt: '2026-01-01T00:00:00.000Z'),
      );
      final incoming = doc(
        [],
        [],
        const VaultSettings(theme: AppTheme.light, updatedAt: '2026-01-02T00:00:00.000Z'),
      );
      expect(mergeVaults(local, incoming).settings.theme, AppTheme.light);
      expect(mergeVaults(local, incoming, addOnly: true).settings.theme, AppTheme.dark);
      expect(mergeVaults(incoming, local).settings.theme, AppTheme.light);
    });
  });

  group('settings', () {
    test('fall back per field instead of failing on damaged values', () {
      final settings = VaultSettings.fromJson({
        'theme': 'neon',
        'accent': 'blue',
        'language': 'tr',
        'autoLockSeconds': 7,
        'clipboardClearSeconds': 60,
        'font': 'Not A Font!',
        'generator': {
          'length': 999,
          'lowercase': false,
          'uppercase': false,
          'digits': false,
          'symbols': false,
        },
      });
      expect(settings.theme, AppTheme.system);
      expect(settings.accent, defaultAccent);
      expect(settings.language, AppLanguage.tr);
      expect(settings.autoLockSeconds, 300);
      expect(settings.clipboardClearSeconds, 60);
      expect(settings.font, defaultFont);
      expect(VaultSettings.fromJson({'font': 'rubik'}).font, 'rubik');
      expect(settings.generator.length, 128);
      expect(settings.generator.lowercase, isTrue);
    });

    test('timestamps are validated strictly', () {
      expect(parseTimestamp('2026-02-29T00:00:00.000Z'), isNull);
      expect(parseTimestamp('2028-02-29T00:00:00Z'), isNotNull);
      expect(parseTimestamp('2026-13-01T00:00:00.000Z'), isNull);
      expect(parseTimestamp('2026-01-01 00:00:00'), isNull);
      expect(isoTimestamp(DateTime.utc(2026, 1, 2, 3, 4, 5, 6, 7)), '2026-01-02T03:04:05.006Z');
    });
  });

  test('reads entries written before templates existed', () {
    final data = VaultItemData.fromJson({
      'type': 'login',
      'title': 'Old',
      'username': 'me',
      'password': 'pw',
      'url': 'https://x.example',
      'notes': '',
      'totp': '',
      'favorite': false,
    })!;
    expect((data.username, data.password, data.url), ('me', 'pw', 'https://x.example'));
  });
}