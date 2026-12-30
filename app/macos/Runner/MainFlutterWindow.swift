import Cocoa
import FlutterMacOS
import Security

class MainFlutterWindow: NSWindow {
  private var secretsChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.title = "Password Bank"
    self.minSize = NSSize(width: 420, height: 560)
    // Keep vault contents out of screenshots, screen recordings and screen sharing.
    self.sharingType = .none

    RegisterGeneratedPlugins(registry: flutterViewController)
    secretsChannel = FlutterMethodChannel(
      name: "password_bank/secrets", binaryMessenger: flutterViewController.engine.binaryMessenger)
    secretsChannel?.setMethodCallHandler(Self.handleSecrets)

    super.awakeFromNib()
  }

  /// Small secrets (the device key) in the login Keychain, for this app only.
  private static func handleSecrets(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any], let name = args["name"] as? String else {
      return result(FlutterError(code: "args", message: nil, details: nil))
    }
    let base: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "app.passwordbank.vault.secrets",
      kSecAttrAccount as String: name,
    ]
    switch call.method {
    case "read":
      var query = base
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
      SecItemDelete(base as CFDictionary)
      var item = base
      item[kSecValueData as String] = data
      item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      let status = SecItemAdd(item as CFDictionary, nil)
      status == errSecSuccess
        ? result(nil) : result(FlutterError(code: "failed", message: "\(status)", details: nil))
    case "delete":
      SecItemDelete(base as CFDictionary)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
