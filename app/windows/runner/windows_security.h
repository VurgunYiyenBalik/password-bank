#ifndef RUNNER_WINDOWS_SECURITY_H_
#define RUNNER_WINDOWS_SECURITY_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <map>
#include <memory>
#include <mutex>

// Windows Hello for the vault ("password_bank/windows_hello" channel).
//
// A key pair that only this app uses is created in Windows Hello (backed by the TPM when
// available). Unlocking asks Hello to sign a fixed challenge; the signature (RSA PKCS#1 v1.5, so
// always the same for the same key) is turned into an encryption key in Dart. Without the user's
// face, fingerprint or PIN there is no signature, so the stored secret can't be decrypted.
class WindowsSecurity {
 public:
  WindowsSecurity(flutter::BinaryMessenger* messenger, HWND window);
  ~WindowsSecurity();

  // Delivers results of background work on the platform thread. Call from the window procedure;
  // returns true when the message was ours.
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

  static constexpr UINT kResultMessage = WM_APP + 0x51;

 private:
  using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

  struct Outcome {
    bool ok = false;
    flutter::EncodableValue value;
    std::string error_code;
    std::string error_message;
  };

  void Run(Result result, std::function<Outcome()> work);

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::mutex mutex_;
  std::map<WPARAM, std::pair<Result, Outcome>> pending_;
  WPARAM next_id_ = 1;
};

#endif  // RUNNER_WINDOWS_SECURITY_H_
