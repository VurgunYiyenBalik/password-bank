import Flutter
import LocalAuthentication
import Security
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var platform: PasswordBankPlatform?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PasswordBankPlatform")
    if let messenger = registrar?.messenger() {
      platform = PasswordBankPlatform(messenger: messenger)
    }
  }
}

/// Platform side of Password Bank on iOS:
/// - "password_bank/secrets": small secrets in the Keychain, this device only, never in backups;
/// - "password_bank/biometrics": the vault's unlock secret in a Keychain item that requires
///   Face ID / Touch ID and stops working when the enrolled faces or fingers change;
/// - "password_bank/files": exporting a file with the system document picker;
/// - "password_bank/clipboard": copies that stay on this device and expire.
final class PasswordBankPlatform: NSObject, UIDocumentPickerDelegate {
  private static let secretsService = "app.passwordbank.vault.secrets"
  private static let biometricService = "app.passwordbank.vault.biometric"
  private static let biometricAccount = "unlock-secret"

  private var channels: [FlutterMethodChannel] = []
  private var pendingSave: (url: URL, result: FlutterResult)?
  private var copiedText: String?

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    let secrets = FlutterMethodChannel(name: "password_bank/secrets", binaryMessenger: messenger)
    secrets.setMethodCallHandler { [weak self] call, result in self?.handleSecrets(call, result) }
    let biometrics = FlutterMethodChannel(name: "password_bank/biometrics", binaryMessenger: messenger)
    biometrics.setMethodCallHandler { [weak self] call, result in self?.handleBiometrics(call, result) }
    let files = FlutterMethodChannel(name: "password_bank/files", binaryMessenger: messenger)
    files.setMethodCallHandler { [weak self] call, result in self?.handleFiles(call, result) }
    let clipboard = FlutterMethodChannel(name: "password_bank/clipboard", binaryMessenger: messenger)
    clipboard.setMethodCallHandler { [weak self] call, result in self?.handleClipboard(call, result) }
    channels = [secrets, biometrics, files, clipboard]

    // The app switcher takes a snapshot when the app leaves the foreground: cover the vault first.
    NotificationCenter.default.addObserver(
      self, selector: #selector(coverWindow(_:)), name: UIScene.willDeactivateNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(uncoverWindow(_:)), name: UIScene.didActivateNotification, object: nil)
  }

  // MARK: - App switcher privacy

  private var privacyCovers: [ObjectIdentifier: UIView] = [:]

  @objc private func coverWindow(_ notification: Notification) {
    guard let scene = notification.object as? UIWindowScene, privacyCovers[ObjectIdentifier(scene)] == nil,
      let window = scene.windows.first
    else { return }
    let cover = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
    cover.frame = window.bounds
    cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(cover)
    privacyCovers[ObjectIdentifier(scene)] = cover
  }

  @objc private func uncoverWindow(_ notification: Notification) {
    guard let scene = notification.object as? UIWindowScene else { return }
    privacyCovers.removeValue(forKey: ObjectIdentifier(scene))?.removeFromSuperview()
  }

  // MARK: - Secrets

  private func secretQuery(_ name: String) -> [String: Any] {
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.secretsService,
      kSecAttrAccount as String: name,
    ]
  }

  private func handleSecrets(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any], let name = args["name"] as? String else {
      return result(FlutterError(code: "args", message: nil, details: nil))
    }
    switch call.method {
    case "read":
      var query = secretQuery(name)
      query[kSecReturnData as String] = true
      query[kSecMatchLimit as String] = kSecMatchLimitOne
      var item: CFTypeRef?
      let status = SecItemCopyMatching(query as CFDictionary, &item)
      if status == errSecSuccess, let data = item as? Data {
        result(data.base64EncodedString())
      } else {
        result(nil)
      }
    case "write":
      guard let value = args["value"] as? String, let data = Data(base64Encoded: value) else {
        return result(FlutterError(code: "args", message: nil, details: nil))
      }
      SecItemDelete(secretQuery(name) as CFDictionary)
      var item = secretQuery(name)
      item[kSecValueData as String] = data
      item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      let status = SecItemAdd(item as CFDictionary, nil)
      status == errSecSuccess
        ? result(nil) : result(FlutterError(code: "failed", message: "\(status)", details: nil))
    case "delete":
      SecItemDelete(secretQuery(name) as CFDictionary)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Biometrics

  private var biometricQuery: [String: Any] {
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.biometricService,
      kSecAttrAccount as String: Self.biometricAccount,
    ]
  }

  private func handleBiometrics(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let prompt = args["prompt"] as? String ?? "Password Bank"
    switch call.method {
    case "isAvailable":
      result(LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil))
    case "enable":
      guard let secret = (args["secret"] as? String)?.data(using: .utf8) else {
        return result(FlutterError(code: "args", message: nil, details: nil))
      }
      // The user confirms first; the item itself then requires biometrics for every read.
      LAContext().evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: prompt) {
        success, error in
        DispatchQueue.main.async {
          guard success else {
            return result(FlutterError(code: self.isCancel(error) ? "cancelled" : "failed",
                                       message: error?.localizedDescription, details: nil))
          }
          guard
            let access = SecAccessControlCreateWithFlags(
              nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil)
          else {
            return result(FlutterError(code: "failed", message: "access control", details: nil))
          }
          SecItemDelete(self.biometricQuery as CFDictionary)
          var item = self.biometricQuery
          item[kSecValueData as String] = secret
          item[kSecAttrAccessControl as String] = access
          let status = SecItemAdd(item as CFDictionary, nil)
          status == errSecSuccess
            ? result(true) : result(FlutterError(code: "failed", message: "\(status)", details: nil))
        }
      }
    case "unlock":
      let context = LAContext()
      context.localizedReason = prompt
      var query = biometricQuery
      query[kSecReturnData as String] = true
      query[kSecMatchLimit as String] = kSecMatchLimitOne
      query[kSecUseAuthenticationContext as String] = context
      DispatchQueue.global(qos: .userInitiated).async {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        DispatchQueue.main.async {
          switch status {
          case errSecSuccess:
            if let data = item as? Data, let secret = String(data: data, encoding: .utf8) {
              result(secret)
            } else {
              result(FlutterError(code: "invalidated", message: nil, details: nil))
            }
          case errSecUserCanceled:
            result(FlutterError(code: "cancelled", message: nil, details: nil))
          case errSecItemNotFound, errSecAuthFailed:
            // Faces or fingers changed (the item is gone for good) or it was never stored.
            SecItemDelete(self.biometricQuery as CFDictionary)
            result(FlutterError(code: "invalidated", message: nil, details: nil))
          default:
            result(FlutterError(code: "failed", message: "\(status)", details: nil))
          }
        }
      }
    case "disable":
      SecItemDelete(biometricQuery as CFDictionary)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func isCancel(_ error: Error?) -> Bool {
    guard let code = (error as? LAError)?.code else { return false }
    return code == .userCancel || code == .appCancel || code == .systemCancel || code == .userFallback
  }

  // MARK: - Files

  private func handleFiles(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard call.method == "save", let args = call.arguments as? [String: Any],
      let name = args["name"] as? String, let content = args["content"] as? String
    else { return result(FlutterMethodNotImplemented) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString, isDirectory: true)
    let url = folder.appendingPathComponent(name)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try content.write(to: url, atomically: true, encoding: .utf8)
    } catch {
      return result(FlutterError(code: "failed", message: error.localizedDescription, details: nil))
    }
    guard let presenter = topViewController() else {
      try? FileManager.default.removeItem(at: folder)
      return result(FlutterError(code: "failed", message: "no window", details: nil))
    }
    pendingSave?.result(false)
    pendingSave = (url, result)
    let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
    picker.delegate = self
    presenter.present(picker, animated: true)
  }

  private func finishSave(_ saved: Bool) {
    guard let pending = pendingSave else { return }
    pendingSave = nil
    // The temporary copy is plaintext only for CSV, but never keep it around.
    try? FileManager.default.removeItem(at: pending.url.deletingLastPathComponent())
    pending.result(saved)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    finishSave(true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finishSave(false)
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }

  // MARK: - Clipboard

  private func handleClipboard(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "copy":
      guard let args = call.arguments as? [String: Any], let text = args["text"] as? String else {
        return result(FlutterError(code: "args", message: nil, details: nil))
      }
      let seconds = args["clearAfterSeconds"] as? Int ?? 0
      var options: [UIPasteboard.OptionsKey: Any] = [.localOnly: true]
      if seconds > 0 { options[.expirationDate] = Date().addingTimeInterval(TimeInterval(seconds)) }
      UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options: options)
      copiedText = text
      result(nil)
    case "clear":
      if let copied = copiedText, UIPasteboard.general.string == copied {
        UIPasteboard.general.items = []
      }
      copiedText = nil
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
