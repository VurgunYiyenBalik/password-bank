import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:password_bank_core/password_bank_core.dart';

/// Turkish and English texts, side by side so neither can be forgotten.
final class L {
  const L(this.tr);

  final bool tr;

  static L of(BuildContext context) => Localizations.of<L>(context, L) ?? const L(false);

  static Locale resolve(AppLanguage language) => switch (language) {
    AppLanguage.tr => const Locale('tr'),
    AppLanguage.en => const Locale('en'),
    AppLanguage.system =>
      PlatformDispatcher.instance.locale.languageCode == 'tr'
          ? const Locale('tr')
          : const Locale('en'),
  };

  String _(String turkish, String english) => tr ? turkish : english;
  String get languageCode => tr ? 'tr' : 'en';

  // ---- general -------------------------------------------------------------------------
  String get appName => 'Password Bank';
  String get cancel => _('Vazgeç', 'Cancel');
  String get save => _('Kaydet', 'Save');
  String get done => _('Tamam', 'Done');
  String get close => _('Kapat', 'Close');
  String get delete => _('Sil', 'Delete');
  String get discard => _('Değişiklikleri at', 'Discard changes');
  String get keepEditing => _('Düzenlemeye devam et', 'Keep editing');
  String get edit => _('Düzenle', 'Edit');
  String get copy => _('Kopyala', 'Copy');
  String get copied => _('Kopyalandı', 'Copied');
  String copiedClears(int seconds) => _(
    'Kopyalandı · $seconds sn sonra panodan silinir',
    'Copied · cleared from the clipboard in $seconds s',
  );
  String get show => _('Göster', 'Show');
  String get hide => _('Gizle', 'Hide');
  String get back => _('Geri', 'Back');
  String get continueLabel => _('Devam', 'Continue');
  String get retry => _('Tekrar dene', 'Try again');
  String get lockNow => _('Kilitle', 'Lock');
  String get search => _('Ara', 'Search');
  String get open => _('Aç', 'Open');
  String get choose => _('Seç', 'Choose');
  String get turnOff => _('Kapat', 'Turn off');
  String get never => _('Hiçbir zaman', 'Never');

  // ---- startup ---------------------------------------------------------------------------
  String get alreadyRunningTitle => _('Password Bank zaten açık', 'Password Bank is already open');
  String get alreadyRunningBody => _(
    'Kasa aynı anda yalnızca bir pencerede açık olabilir. Açık olan pencereyi kullanın.',
    'The vault can be open in one window only. Use the window that is already open.',
  );
  String get selfTestFailedTitle => _('Güvenlik denetimi başarısız', 'Security check failed');
  String get selfTestFailedBody => _(
    'Bu kurulumdaki şifreleme kodu beklenen sonuçları üretmedi. Kasanızı korumak için uygulama anahtar üretmiyor. Uygulamayı yeniden kurun.',
    'The encryption code of this installation did not produce the expected results. To protect your vault the app derives no keys. Reinstall the app.',
  );
  String get startupFailedTitle => _('Uygulama başlatılamadı', 'The app could not start');
  String get startupFailedBody =>
      _('Kasa depolama alanı açılamadı.', 'The vault storage could not be opened.');

  // ---- welcome / create / open -----------------------------------------------------------
  String get tagline => _(
    'Şifreleriniz tek bir şifreli dosyada, yalnızca sizin cihazlarınızda. Sunucu yok, hesap yok.',
    'Your passwords in one encrypted file, only on your devices. No server, no account.',
  );
  String get createVault => _('Yeni kasa oluştur', 'Create a new vault');
  String get createVaultHint =>
      _('Bu cihazda boş bir kasa ile başlayın.', 'Start with an empty vault on this device.');
  String get openVaultFile => _('Kasa dosyası aç', 'Open a vault file');
  String get openVaultFileHint => _(
    'Başka bir cihazdan veya yedekten aldığınız .pbvault dosyasını açın; kayıtlar ve ayarlar geri gelir.',
    'Open a .pbvault file from another device or a backup; entries and settings come back.',
  );
  String get deviceKeyLost => _(
    'Bu cihazda saklanan kasa artık okunamıyor (cihaz anahtarı yok; örneğin uygulama verileri başka bir bilgisayara taşınmış). Okunamayan kopya silinmedi, kenara alındı. Dışa aktardığınız kasa dosyasını açın.',
    'The vault stored on this device can no longer be read (its device key is gone, e.g. the app data was moved to another computer). The unreadable copy was set aside, not deleted. Open a vault file you exported.',
  );
  String get storageUnreadable => _(
    'Bu cihazda saklanan kasa dosyası bozuk. Kenara alındı; dışa aktardığınız kasa dosyasını açın.',
    'The vault file stored on this device is damaged. It was set aside; open a vault file you exported.',
  );
  String get createTitle => _('Ana şifrenizi belirleyin', 'Choose your master password');
  String get createBody => _(
    'Kasanız bu şifreyle şifrelenir. Kimse — biz de — bu şifreyi sıfırlayamaz; yalnızca kurtarma anahtarı ile yenisini belirleyebilirsiniz.',
    'Your vault is encrypted with this password. Nobody — not even us — can reset it; only the recovery key lets you set a new one.',
  );
  String get masterPassword => _('Ana şifre', 'Master password');
  String get newMasterPassword => _('Yeni ana şifre', 'New master password');
  String get currentMasterPassword => _('Mevcut ana şifre', 'Current master password');
  String get confirmMasterPassword => _('Ana şifreyi tekrar girin', 'Repeat the master password');
  String get passwordsDontMatch => _('Şifreler eşleşmiyor.', "The passwords don't match.");
  String get masterPasswordRules => _(
    'En az 12 karakter ve "çok güçlü" seviyesi. Uzun bir cümle (ör. dört rastgele kelime) hem güçlü hem akılda kalıcıdır.',
    'At least 12 characters and "very strong". A long phrase (e.g. four random words) is both strong and memorable.',
  );
  String get openFileTitle => _('Kasa dosyasını açın', 'Open the vault file');
  String get filePassword => _('Dosyanın ana şifresi', "The file's master password");
  String get forgotPassword => _('Şifremi unuttum', 'I forgot the password');

  // ---- recovery key -------------------------------------------------------------------------
  String get recoveryKey => _('Kurtarma anahtarı', 'Recovery key');
  String get recoveryKeyTitle => _('Kurtarma anahtarınızı saklayın', 'Save your recovery key');
  String get recoveryKeyBody => _(
    'Ana şifrenizi unutursanız kasanızı yalnızca bu anahtarla açabilirsiniz. Yalnızca şimdi gösteriliyor: yazdırın veya kâğıda yazıp güvenli bir yerde saklayın. Önceki kurtarma anahtarı artık geçersiz.',
    'If you forget your master password, only this key can open your vault. It is shown only now: print it or write it down and keep it somewhere safe. Any previous recovery key no longer works.',
  );
  String get recoveryKeySaved =>
      _('Kurtarma anahtarımı güvenli bir yere kaydettim', 'I saved my recovery key somewhere safe');
  String get saveRecoveryKeyFile => _('Metin dosyası olarak kaydet', 'Save as a text file');
  String get recoveryKeyFileWarning => _(
    'Dosyayı kasa dosyasıyla aynı yerde (ör. aynı OneDrive klasöründe) tutmayın.',
    "Don't keep it in the same place as the vault file (e.g. the same OneDrive folder).",
  );
  String recoveryKeyFileContent(String key, String date) => _(
    'Password Bank kurtarma anahtarı\nOluşturulma: $date\n\n$key\n\nAna şifrenizi unutursanız bu anahtarla yeni bir şifre belirleyebilirsiniz.\nBu dosyayı kasa dosyasından ayrı, güvenli bir yerde saklayın.\n',
    'Password Bank recovery key\nCreated: $date\n\n$key\n\nIf you forget your master password, this key lets you set a new one.\nKeep this file somewhere safe, apart from the vault file.\n',
  );
  String get recoveryKeyUnconfirmed => _(
    'Son kurtarma anahtarınızın kaydedildiği onaylanmadı. Yeni bir anahtar oluşturup saklayın.',
    "Saving your latest recovery key wasn't confirmed. Create a new key and keep it safe.",
  );
  String get createNewRecoveryKey =>
      _('Yeni kurtarma anahtarı oluştur', 'Create a new recovery key');
  String get recoverTitle =>
      _('Kurtarma anahtarı ile yeni şifre', 'New password with the recovery key');
  String get recoverBody => _(
    'Kurtarma anahtarınızı ve yeni bir ana şifre girin. Kayıtlarınız korunur; ardından yeni bir kurtarma anahtarı verilir.',
    'Enter your recovery key and a new master password. Your entries are kept; you then get a new recovery key.',
  );
  String get setNewPassword => _('Yeni şifreyi belirle', 'Set the new password');

  // ---- unlock -----------------------------------------------------------------------------
  String get unlockTitle => _('Kasa kilitli', 'Vault locked');
  String get unlock => _('Kilidi aç', 'Unlock');
  String get unlocking => _('Açılıyor…', 'Unlocking…');
  String get useBiometrics => _('Biyometrik ile aç', 'Unlock with biometrics');
  String get removeVaultFromDevice =>
      _('Kasayı bu cihazdan kaldır', 'Remove the vault from this device');

  // ---- home -------------------------------------------------------------------------------
  String get vault => _('Kasa', 'Vault');
  String get generator => _('Şifre üretici', 'Generator');
  String get trash => _('Çöp kutusu', 'Recycle bin');
  String get settings => _('Ayarlar', 'Settings');
  String get allItems => _('Tümü', 'All');
  String get favorites => _('Favoriler', 'Favorites');
  String get addItem => _('Yeni kayıt', 'New entry');
  String itemCount(int count) => _('$count kayıt', count == 1 ? '1 entry' : '$count entries');
  String get searchHint =>
      _('Başlık, kullanıcı, site veya notlarda ara', 'Search titles, users, sites or notes');
  String get emptyVaultTitle => _('Kasanız boş', 'Your vault is empty');
  String get emptyVaultBody => _(
    'İlk kaydınızı ekleyin ya da başka bir uygulamadan CSV içe aktarın.',
    'Add your first entry or import a CSV from another app.',
  );
  String noResults(String query) => _('"$query" için sonuç yok', 'No results for "$query"');
  String get noFavorites => _('Henüz favori yok', 'No favorites yet');
  String get selectItem => _('Bir kayıt seçin', 'Select an entry');
  String get neverExported => _(
    'Kasa henüz dışa aktarılmadı. Bu cihaz kaybolursa kayıtlarınız da kaybolur.',
    "The vault hasn't been exported yet. If this device is lost, so are your entries.",
  );
  String get unexportedChanges => _(
    'Son dışa aktarmadan sonra değişiklik var. Yedeğinizi güncelleyin.',
    'There are changes since the last export. Update your backup.',
  );
  String get exportNow => _('Şimdi dışa aktar', 'Export now');
  String get exported => _('Kasa dosyası kaydedildi', 'Vault file saved');
  String lockWarning(int seconds) =>
      _('Kasa $seconds sn içinde kilitlenecek', 'The vault locks in $seconds s');
  String get stayUnlocked => _('Açık kalsın', 'Stay unlocked');

  // ---- items --------------------------------------------------------------------------------
  String get title => _('Başlık', 'Title');
  String get username => _('Kullanıcı adı / e-posta', 'Username / email');
  String get password => _('Şifre', 'Password');
  String get website => _('Web sitesi', 'Website');
  String get notes => _('Notlar', 'Notes');
  String get totp => _('Doğrulama kodu (2FA)', 'Authenticator (2FA)');
  String get totpHint =>
      _('Kurulum anahtarı veya otpauth:// bağlantısı', 'Setup key or otpauth:// link');
  String get totpInvalid => _('Geçerli bir kurulum anahtarı değil.', 'Not a valid setup key.');
  String get favorite => _('Favori', 'Favorite');
  String get newItemTitle => _('Yeni kayıt', 'New entry');
  String get editItemTitle => _('Kaydı düzenle', 'Edit entry');
  String get titleRequired => _('Başlık gerekli.', 'A title is required.');
  String get saved => _('Kaydedildi', 'Saved');
  String get generate => _('Şifre üret', 'Generate');
  String get openWebsite => _('Siteyi aç', 'Open website');
  String get moveToTrash => _('Çöp kutusuna taşı', 'Move to recycle bin');
  String get movedToTrash => _('Çöp kutusuna taşındı', 'Moved to the recycle bin');
  String get discardTitle => _('Değişiklikler kaydedilmedi', 'Unsaved changes');
  String get discardBody => _('Yaptığınız değişiklikler kaybolacak.', 'Your changes will be lost.');
  String get created => _('Oluşturuldu', 'Created');
  String get modified => _('Değiştirildi', 'Modified');
  String get unsafeLink => _(
    'Bu bağlantı güvenli bir web adresi değil, açılmadı.',
    'This link is not a safe web address and was not opened.',
  );
  String get itemGone => _(
    'Bu kayıt artık yok (başka bir kopyayla birleştirilirken silinmiş olabilir).',
    'This entry no longer exists (it may have been deleted by a merge).',
  );

  // ---- generator ------------------------------------------------------------------------
  String get length => _('Uzunluk', 'Length');
  String get lowercase => _('Küçük harf (a-z)', 'Lowercase (a-z)');
  String get uppercase => _('Büyük harf (A-Z)', 'Uppercase (A-Z)');
  String get digits => _('Rakam (0-9)', 'Digits (0-9)');
  String get symbols => _('Sembol (!@#…)', 'Symbols (!@#…)');
  String get excludeAmbiguous =>
      _('Karışan karakterleri çıkar (I, l, 1, O, 0)', 'Leave out look-alikes (I, l, 1, O, 0)');
  String get regenerate => _('Yeniden üret', 'Regenerate');
  String get usePassword => _('Bu şifreyi kullan', 'Use this password');

  // ---- strength ---------------------------------------------------------------------------
  String strengthLabel(int score) => switch (score) {
    0 => _('Çok zayıf', 'Very weak'),
    1 => _('Zayıf', 'Weak'),
    2 => _('Orta', 'Fair'),
    3 => _('Güçlü', 'Strong'),
    _ => _('Çok güçlü', 'Very strong'),
  };
  String strengthWarning(StrengthWarning warning) => switch (warning) {
    StrengthWarning.tooShort => _('Çok kısa.', 'Too short.'),
    StrengthWarning.common => _('Çok yaygın bir şifre.', 'A very common password.'),
    StrengthWarning.dictionaryWord => _(
      'Bilinen bir kelime veya isim içeriyor.',
      'Contains a known word or name.',
    ),
    StrengthWarning.repeated => _(
      'Tekrarlar tahmin edilmesi kolaydır.',
      'Repeats are easy to guess.',
    ),
    StrengthWarning.sequence => _(
      'Sıralı karakterler veya klavye dizisi içeriyor.',
      'Contains a sequence or keyboard pattern.',
    ),
    StrengthWarning.date => _('Tarih veya yıl içeriyor.', 'Contains a date or year.'),
    StrengthWarning.containsPersonalInfo => _(
      'Kişisel bilgi içeriyor.',
      'Contains personal information.',
    ),
  };

  // ---- trash ----------------------------------------------------------------------------------
  String get trashEmpty => _('Çöp kutusu boş', 'The recycle bin is empty');
  String get restore => _('Geri yükle', 'Restore');
  String get restored => _('Geri yüklendi', 'Restored');
  String get deleteForever => _('Kalıcı olarak sil', 'Delete permanently');
  String get emptyTrash => _('Çöp kutusunu boşalt', 'Empty the recycle bin');
  String deleteForeverBody(String title) =>
      _('"$title" kalıcı olarak silinecek.', '"$title" will be deleted permanently.');
  String emptyTrashBody(int count) =>
      _('$count kayıt kalıcı olarak silinecek.', '$count entries will be deleted permanently.');
  String deletedAt(String date) => _('Silinme: $date', 'Deleted: $date');

  // ---- settings: appearance --------------------------------------------------------------------
  String get appearance => _('Görünüm', 'Appearance');
  String get theme => _('Tema', 'Theme');
  String get themeSystem => _('Sistem', 'System');
  String get themeLight => _('Açık', 'Light');
  String get themeDark => _('Koyu', 'Dark');
  String get accentColor => _('Vurgu rengi', 'Accent color');
  String get language => _('Dil', 'Language');
  String get languageSystem => _('Sistem dili', 'System language');
  String get settingsInFile => _(
    'Ayarlar kasa dosyasında saklanır: dosyayı başka bir cihazda açtığınızda da geçerlidir.',
    'Settings are stored in the vault file: they apply wherever you open it.',
  );

  // ---- settings: security ------------------------------------------------------------------------
  String get security => _('Güvenlik', 'Security');
  String get autoLock => _('Otomatik kilit', 'Auto-lock');
  String get autoLockHint =>
      _('Bu süre işlem yapılmazsa kasa kilitlenir.', 'The vault locks after this much inactivity.');
  String autoLockOption(int seconds) => switch (seconds) {
    0 => _('Uygulamadan çıkınca / simge durumunda', 'When leaving the app / minimized'),
    -1 => never,
    < 3600 => _('${seconds ~/ 60} dakika', seconds == 60 ? '1 minute' : '${seconds ~/ 60} minutes'),
    _ => _('${seconds ~/ 3600} saat', seconds == 3600 ? '1 hour' : '${seconds ~/ 3600} hours'),
  };
  String get clipboardClear => _('Panoyu temizle', 'Clear clipboard');
  String get clipboardClearHint => _(
    'Kopyalanan şifreler bu süreden sonra panodan silinir.',
    'Copied secrets are removed from the clipboard after this delay.',
  );
  String clipboardOption(int seconds) =>
      seconds == 0 ? never : _('$seconds saniye', '$seconds seconds');
  String get changePassword => _('Ana şifreyi değiştir', 'Change master password');
  String get changePasswordHint => _(
    'Kasa yeni bir anahtar alır ve yeni bir kurtarma anahtarı verilir. Diğer cihazlar, yeni dosyayı içe aktarınca yeni şifreyi kullanır.',
    'The vault gets a new key and you get a new recovery key. Other devices use the new password once they import the new file.',
  );
  String get passwordChanged => _('Ana şifre değiştirildi', 'Master password changed');
  String get rotateRecoveryKey => _('Kurtarma anahtarını yenile', 'Replace the recovery key');
  String get rotateRecoveryKeyHint =>
      _('Eski kurtarma anahtarı çalışmaz hale gelir.', 'The old recovery key stops working.');
  String get biometricUnlock => _('Biyometrik kilit açma', 'Biometric unlock');
  String get windowsHello => _('Windows Hello ile kilit açma', 'Unlock with Windows Hello');
  String get biometricHint => _(
    'Kasa, ana şifreyi yazmadan parmak izi, yüz veya PIN ile açılır. Bu yalnızca bu cihazda geçerlidir.',
    'Unlock without typing the master password, with fingerprint, face or PIN. Applies to this device only.',
  );
  String get biometricUnavailable =>
      _('Bu cihazda kullanılamıyor.', 'Not available on this device.');
  String biometricName(String platform) => switch (platform) {
    'windows' => 'Windows Hello',
    'ios' => 'Face ID / Touch ID',
    _ => _('Parmak izi / yüz', 'Fingerprint / face'),
  };
  String unlockWith(String name) => _('$name ile aç', 'Unlock with $name');
  String get biometricPrompt =>
      _('Password Bank kasasının kilidini açın', 'Unlock your Password Bank vault');
  String get biometricEnablePrompt =>
      _('Biyometrik kilit açmayı etkinleştirin', 'Turn on biometric unlock');
  String get biometricOn => _('Biyometrik kilit açma etkin', 'Biometric unlock is on');
  String get biometricInvalidated => _(
    'Biyometrik kilit açma artık geçerli değil (şifre değişmiş veya biyometri yeniden ayarlanmış olabilir). Ana şifrenizle açın; Ayarlar\'dan yeniden etkinleştirebilirsiniz.',
    'Biometric unlock no longer works (the password or the biometrics may have changed). Use your master password; you can turn it on again in Settings.',
  );

  // ---- settings: data ------------------------------------------------------------------------------
  String get data => _('Yedekleme ve aktarım', 'Backup & transfer');
  String get vaultFile => _('Kasa dosyası', 'Vault file');
  String get vaultFileHint => _(
    'Şifreli .pbvault dosyası kayıtlarınızı ve ayarlarınızı içerir. Başka bir cihazda içe aktarabilir veya yedek olarak saklayabilirsiniz; ana şifre olmadan okunamaz.',
    'The encrypted .pbvault file holds your entries and settings. Import it on another device or keep it as a backup; it is unreadable without the master password.',
  );
  String get exportVaultFile => _('Kasa dosyasını dışa aktar', 'Export vault file');
  String get importVaultFile => _('Kasa dosyasını içe aktar', 'Import vault file');
  String get importVaultFileHint => _(
    'Başka bir cihazdaki kopyayı bu kasa ile birleştirir: her kaydın en yeni hali kalır.',
    'Merges a copy from another device into this vault: the newest version of every entry is kept.',
  );
  String lastExported(String date) => _('Son dışa aktarma: $date', 'Last export: $date');
  String get notExportedYet => _('Henüz dışa aktarılmadı', 'Not exported yet');
  String get filePasswordPrompt => _(
    'Bu dosya farklı bir şifre kullanıyor. Dosyanın ana şifresini veya kurtarma anahtarını girin.',
    'This file uses another password. Enter its master password or recovery key.',
  );
  String get useRecoveryKeyInstead => _('Kurtarma anahtarı kullan', 'Use the recovery key');
  String get usePasswordInstead => _('Ana şifre kullan', 'Use the master password');
  String get outdatedFile => _(
    'Bu dosya, kasanın şifresi veya kurtarma anahtarı değişmeden önce alınmış. Tamamen birleştirilemez; yalnızca bu kasada olmayan kayıtları eklenebilir (o zamanki şifresiyle).',
    'This file was made before the vault password or recovery key changed. It cannot be merged completely; only entries this vault lacks can be added (with the password it had then).',
  );
  String get addMissingEntries => _('Eksik kayıtları ekle', 'Add missing entries');
  String mergeResult(int added, int updated, int removed) => _(
    '$added eklendi, $updated güncellendi, $removed silindi.',
    '$added added, $updated updated, $removed removed.',
  );
  String get mergedNothing => _(
    'Değişiklik yok: iki kopya zaten aynı.',
    'Nothing changed: both copies were already the same.',
  );
  String get settingsMerged => _('Ayarlar da güncellendi.', 'Settings were updated too.');
  String get otherVault => _(
    'Bu dosya başka bir kasaya ait: yalnızca kayıtları eklendi, şifreniz değişmedi.',
    'This file belongs to another vault: only its entries were added, your password is unchanged.',
  );
  String get keysReplaced => _(
    'Şifre başka bir cihazda değiştirilmiş; artık bu cihazda da yeni şifre geçerli.',
    'The password was changed on another device; the new password now applies here too.',
  );
  String get autoBackup => _('Otomatik yedek', 'Automatic backup');
  String get autoBackupHint => _(
    'Her değişiklikten sonra şifreli kasa dosyası seçtiğiniz klasöre (ör. OneDrive) yazılır. Her gün için bir dosya tutulur.',
    'After every change the encrypted vault file is written to a folder you choose (e.g. OneDrive). One file per day is kept.',
  );
  String get chooseFolder => _('Klasör seç', 'Choose folder');
  String get backupNow => _('Şimdi yedekle', 'Back up now');
  String backupKeep(int days) => _('Son $days günü sakla', 'Keep the last $days days');
  String lastBackup(String date) => _('Son yedek: $date', 'Last backup: $date');
  String backupFailed(String reason) => _('Yedek yazılamadı: $reason', 'Backup failed: $reason');
  String get backupOff => _('Kapalı', 'Off');
  String get csv => _('CSV (başka uygulamalar)', 'CSV (other apps)');
  String get importCsv => _('CSV içe aktar', 'Import CSV');
  String get importCsvHint => _(
    'Bitwarden, Chrome, Edge, Firefox, eski Password Bank Windows uygulaması ve benzeri CSV dosyaları.',
    'Bitwarden, Chrome, Edge, Firefox, the old Password Bank Windows app and similar CSV files.',
  );
  String csvReady(int count, int skipped) => _(
    '$count kayıt içe aktarılmaya hazır${skipped > 0 ? ' ($skipped satır atlandı)' : ''}.',
    '$count entries ready to import${skipped > 0 ? ' ($skipped rows skipped)' : ''}.',
  );
  String csvImported(int added, int duplicates) => _(
    '$added kayıt eklendi${duplicates > 0 ? ', $duplicates aynı kayıt atlandı' : ''}.',
    '$added entries added${duplicates > 0 ? ', $duplicates duplicates skipped' : ''}.',
  );
  String get nothingToImport => _(
    'Dosyada içe aktarılacak kayıt bulunamadı.',
    'No entries to import were found in the file.',
  );
  String get importedTitle => _('İçe aktarılan', 'Imported');
  String get exportCsv => _('CSV dışa aktar', 'Export CSV');
  String get exportCsvWarning => _(
    'CSV dosyası ŞİFRELENMEZ: dosyayı ele geçiren herkes tüm şifrelerinizi okuyabilir. Yalnızca başka bir uygulamaya geçmek için kullanın ve sonra silin.',
    'A CSV file is NOT encrypted: anyone who gets it can read all your passwords. Use it only to move to another app, then delete it.',
  );
  String get dangerZone => _('Tehlikeli bölge', 'Danger zone');
  String get removeVaultBody => _(
    'Kasa bu cihazdan silinir. Dışa aktarmadığınız değişiklikler kalıcı olarak kaybolur. Kasa dosyanız varsa sonra tekrar açabilirsiniz.',
    'The vault is deleted from this device. Changes you did not export are lost for good. If you have a vault file you can open it again later.',
  );
  String get typeToConfirm => _('Onaylamak için SİL yazın', 'Type DELETE to confirm');
  String get confirmWord => _('SİL', 'DELETE');
  String get vaultRemoved =>
      _('Kasa bu cihazdan kaldırıldı', 'The vault was removed from this device');

  // ---- about ----------------------------------------------------------------------------------------
  String get about => _('Hakkında', 'About');
  String version(String value) => _('Sürüm $value', 'Version $value');
  String get aboutBody => _(
    'Uçtan uca şifreli şifre yöneticisi. Kasa, ana şifrenizden Argon2id (64 MiB) ile türetilen anahtarla XChaCha20-Poly1305 kullanılarak şifrelenir. Hiçbir şey internete gönderilmez.',
    'An end-to-end encrypted password manager. The vault is encrypted with XChaCha20-Poly1305 under a key derived from your master password with Argon2id (64 MiB). Nothing is sent over the internet.',
  );
  String get selfTestPassed => _('Şifreleme öz denetimi: başarılı', 'Encryption self-test: passed');

  // ---- templates ------------------------------------------------------------------------------------
  String typeLabel(String type) => switch (type) {
    ItemTypes.login => _('Hesap', 'Account'),
    ItemTypes.license => _('Lisans anahtarı', 'License key'),
    ItemTypes.card => _('Banka kartı', 'Payment card'),
    ItemTypes.wifi => _('Wi-Fi', 'Wi-Fi'),
    ItemTypes.note => _('Güvenli not', 'Secure note'),
    _ => type,
  };
  String typeTab(String type) => switch (type) {
    ItemTypes.login => _('Hesaplar', 'Accounts'),
    ItemTypes.license => _('Lisanslar', 'Licenses'),
    ItemTypes.card => _('Kartlar', 'Cards'),
    ItemTypes.wifi => _('Wi-Fi', 'Wi-Fi'),
    ItemTypes.note => _('Notlar', 'Notes'),
    _ => type,
  };
  String typeHint(String type) => switch (type) {
    ItemTypes.login => _('Site veya uygulama girişi', 'Website or app sign-in'),
    ItemTypes.license => _(
      'Program lisansları ve seri numaraları',
      'Software licenses and serial numbers',
    ),
    ItemTypes.card => _('Kredi ve banka kartları', 'Credit and debit cards'),
    ItemTypes.wifi => _('Kablosuz ağ şifreleri', 'Wireless network passwords'),
    ItemTypes.note => _('Şifreli serbest metin', 'Encrypted free text'),
    _ => '',
  };
  String fieldLabel(String type, String key) => switch (key) {
    'username' => username,
    'password' => type == ItemTypes.wifi ? _('Ağ şifresi', 'Network password') : password,
    'url' =>
      type == ItemTypes.license ? _('Ürün / indirme sayfası', 'Product / download page') : website,
    'totp' => totp,
    'licenseKey' => _('Lisans anahtarı', 'License key'),
    'licensedTo' => _('Lisans sahibi', 'Licensed to'),
    'email' => _('E-posta', 'Email'),
    'version' => _('Sürüm', 'Version'),
    'purchaseDate' => _('Satın alma tarihi', 'Purchase date'),
    'expiryDate' => _('Bitiş tarihi', 'Expiry date'),
    'orderNumber' => _('Sipariş numarası', 'Order number'),
    'cardholder' => _('Kart sahibi', 'Cardholder'),
    'number' => _('Kart numarası', 'Card number'),
    'expiry' => _('Son kullanma (AA/YY)', 'Expiry (MM/YY)'),
    'cvv' => 'CVV',
    'pin' => 'PIN',
    'bank' => _('Banka', 'Bank'),
    'ssid' => _('Ağ adı (SSID)', 'Network name (SSID)'),
    'security' => _('Güvenlik (WPA2, WPA3…)', 'Security (WPA2, WPA3…)'),
    _ => key,
  };
  String get chooseTemplate => _('Ne kaydetmek istiyorsunuz?', 'What do you want to save?');
  String get entryType => _('Kayıt türü', 'Entry type');

  // ---- categories --------------------------------------------------------------------------------
  String get categories => _('Kategoriler', 'Categories');
  String get category => _('Kategori', 'Category');
  String get noCategory => _('Kategori yok', 'No category');
  String get newCategory => _('Yeni kategori', 'New category');
  String get editCategory => _('Kategoriyi düzenle', 'Edit category');
  String get deleteCategory => _('Kategoriyi sil', 'Delete category');
  String get categoryName => _('Kategori adı', 'Category name');
  String get categoryColor => _('Renk', 'Color');
  String get defaultColor => _('Varsayılan', 'Default');
  String deleteCategoryBody(String name) => _(
    '"$name" kategorisi silinecek. Kayıtları silinmez, kategorisiz kalır.',
    'The category "$name" will be deleted. Its entries stay, without a category.',
  );
  String get categoriesHint => _(
    'Kayıtlarınızı kendi kategorilerinizle gruplayın; her kategori ana sayfada ayrı bir sekme olur.',
    'Group your entries with your own categories; each one becomes a tab on the main page.',
  );
  String get noCategoriesYet => _('Henüz kategori yok.', 'No categories yet.');
  String get emptyTab => _('Bu sekmede kayıt yok', 'No entries in this tab');

  // ---- typeface & reminders -----------------------------------------------------------------------
  String get font => _('Yazı tipi', 'Typeface');
  String get systemFont => _('Sistem fontu', 'System font');
  String get fontSample => _('Şifre Bankası · ğüşiöç', 'Password Bank · Aa 123');
  String get exportReminders => _('Dışa aktarma hatırlatması', 'Export reminder');
  String get exportRemindersHint => _(
    'Kasa dışa aktarılmadığında veya son dışa aktarmadan sonra değiştiğinde uyarı gösterir. Otomatik yedek açıksa yedekler de dışa aktarma sayılır.',
    'Shows a notice when the vault was never exported or changed since the last export. With automatic backup on, backups count as exports.',
  );
  String get hideUntilNextChange =>
      _('Bir sonraki değişikliğe kadar gizle', 'Hide until the next change');

  // ---- color picker ------------------------------------------------------------------------------
  String get customColor => _('Özel renk', 'Custom color');
  String get hexCode => _('HEX kodu', 'Hex code');
  String get red => _('Kırmızı', 'Red');
  String get green => _('Yeşil', 'Green');
  String get blue => _('Mavi', 'Blue');
  String get invalidHex =>
      _('#RRGGBB biçiminde bir kod girin (ör. #7C3AED).', 'Enter a #RRGGBB code (e.g. #7C3AED).');
  String get apply => _('Uygula', 'Apply');
  String get preview => _('Önizleme', 'Preview');

  // ---- errors -----------------------------------------------------------------------------------------
  String error(Object? error) => switch (errorCodeOf(error)) {
    ErrorCode.validation => _('Bazı alanlar geçersiz.', 'Some fields are invalid.'),
    ErrorCode.notFound => itemGone,
    ErrorCode.invalidPassword => _('Şifre yanlış.', 'Wrong password.'),
    ErrorCode.invalidRecoveryKey => _('Kurtarma anahtarı yanlış.', 'Wrong recovery key.'),
    ErrorCode.weakPassword => _(
      'Bu şifre ana şifre için yeterince güçlü değil (en az 12 karakter, "çok güçlü").',
      'This password is not strong enough for a master password (12+ characters, "very strong").',
    ),
    ErrorCode.weakKdf => _(
      'Dosyanın güvenlik ayarları kabul edilemez.',
      "The file's security settings are not acceptable.",
    ),
    ErrorCode.decryptionFailed || ErrorCode.invalidVaultFile => _(
      'Dosya bir Password Bank kasası değil, bozuk veya değiştirilmiş.',
      'The file is not a Password Bank vault, or it is damaged or modified.',
    ),
    ErrorCode.noVault => _('Bu cihazda kasa yok.', 'There is no vault on this device.'),
    ErrorCode.vaultExists => _(
      'Bu cihazda zaten bir kasa var.',
      'There is already a vault on this device.',
    ),
    ErrorCode.vaultLocked => _(
      'Kasa kilitlendi. Tekrar açın.',
      'The vault was locked. Unlock it again.',
    ),
    ErrorCode.vaultFull => _(
      'Kasa en fazla 10.000 kayıt tutabilir.',
      'A vault holds at most 10,000 entries.',
    ),
    ErrorCode.outdatedVaultFile => outdatedFile,
    ErrorCode.unsupportedVaultVersion => _(
      'Bu dosya uygulamanın daha yeni bir sürümüyle oluşturulmuş. Uygulamayı güncelleyin.',
      'This file was made by a newer version of the app. Update the app.',
    ),
    ErrorCode.vaultFileTooLarge => _('Dosya çok büyük.', 'The file is too large.'),
    ErrorCode.storage => _(
      'Kasa kaydedilemedi (disk dolu veya erişim yok).',
      'The vault could not be saved (disk full or no access).',
    ),
    ErrorCode.invalidImport => _(
      'Dosya okunamadı veya şifre sütunu yok.',
      'The file could not be read or has no password column.',
    ),
    ErrorCode.invalidTotp => totpInvalid,
    ErrorCode.unknown => _('Beklenmeyen bir hata oluştu.', 'Something went wrong.'),
  };
}

final class LDelegate extends LocalizationsDelegate<L> {
  const LDelegate();

  @override
  bool isSupported(Locale locale) => const ['tr', 'en'].contains(locale.languageCode);

  @override
  Future<L> load(Locale locale) async => L(locale.languageCode == 'tr');

  @override
  bool shouldReload(LDelegate old) => false;
}
