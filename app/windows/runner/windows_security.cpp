#include "windows_security.h"

#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Security.Credentials.h>
#include <winrt/Windows.Security.Cryptography.h>
#include <winrt/Windows.Storage.Streams.h>

#include <atomic>
#include <chrono>
#include <functional>
#include <string>
#include <thread>
#include <vector>

namespace {

using winrt::Windows::Security::Credentials::IKeyCredentialWithWindow;
using winrt::Windows::Security::Credentials::KeyCredentialCreationOption;
using winrt::Windows::Security::Credentials::KeyCredentialManager;
using winrt::Windows::Security::Credentials::KeyCredentialRetrievalResult;
using winrt::Windows::Security::Credentials::KeyCredentialStatus;
using winrt::Windows::Security::Cryptography::BinaryStringEncoding;
using winrt::Windows::Security::Cryptography::CryptographicBuffer;

constexpr wchar_t kCredentialName[] = L"PasswordBank.VaultUnlock";
constexpr wchar_t kChallenge[] = L"password-bank/v2/windows-hello-challenge";

// The window's id for the window-bound Hello APIs (Windows 11 24H2 and later): the prompt then
// belongs to our window. Looked up at run time so older Windows versions still start.
bool WindowIdOf(HWND window, winrt::Windows::UI::WindowId* id) {
  using GetWindowIdFromWindowFn = HRESULT(WINAPI*)(HWND, uint64_t*);
  static GetWindowIdFromWindowFn get_id = [] {
    HMODULE module = ::LoadLibraryExW(L"Windows.UI.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    return module == nullptr ? nullptr
                             : reinterpret_cast<GetWindowIdFromWindowFn>(
                                   ::GetProcAddress(module, "GetWindowIdFromWindow"));
  }();
  uint64_t value = 0;
  if (get_id == nullptr || FAILED(get_id(window, &value))) return false;
  id->Value = value;
  return true;
}

std::string Hex(int32_t code) {
  char buffer[16];
  snprintf(buffer, sizeof(buffer), "0x%08X", static_cast<uint32_t>(code));
  return buffer;
}

// Without a window-bound prompt, Win32 apps get it behind their own window: bring it forward.
void BringPromptToFront(std::atomic<bool>* done) {
  for (int i = 0; i < 60 && !done->load(); i++) {
    HWND prompt = ::FindWindowW(L"Credential Dialog Xaml Host", nullptr);
    if (prompt != nullptr) {
      ::SetForegroundWindow(prompt);
      return;
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(100));
  }
}

std::string StatusName(KeyCredentialStatus status) {
  switch (status) {
    case KeyCredentialStatus::UserCanceled:
      return "cancelled";
    case KeyCredentialStatus::NotFound:
      return "not_found";
    case KeyCredentialStatus::UserPrefersPassword:
      return "prefers_password";
    case KeyCredentialStatus::SecurityDeviceLocked:
      return "locked";
    case KeyCredentialStatus::CredentialAlreadyExists:
      return "exists";
    default:
      return "failed";
  }
}

}  // namespace

WindowsSecurity::WindowsSecurity(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "password_bank/windows_hello",
      &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const std::string& method = call.method_name();
    if (method == "isAvailable") {
      Run(std::move(result), [] {
        Outcome outcome;
        outcome.ok = true;
        outcome.value = flutter::EncodableValue(KeyCredentialManager::IsSupportedAsync().get());
        return outcome;
      });
    } else if (method == "sign") {
      bool create = false;
      if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
        auto it = args->find(flutter::EncodableValue("create"));
        if (it != args->end()) create = std::get<bool>(it->second);
      }
      HWND window = window_;
      Run(std::move(result), [create, window] {
        Outcome outcome;
        winrt::Windows::UI::WindowId window_id{};
        const bool bound = WindowIdOf(window, &window_id);
        std::atomic<bool> done{false};
        std::thread front(BringPromptToFront, &done);
        auto finish = [&] {
          done = true;
          front.join();
        };
        KeyCredentialRetrievalResult retrieval{nullptr};
        if (create && bound) {
          try {
            retrieval = KeyCredentialManager::RequestCreateForWindowAsync(
                            window_id, kCredentialName, KeyCredentialCreationOption::ReplaceExisting)
                            .get();
          } catch (const winrt::hresult_error&) {
            retrieval = nullptr;  // Not available on this Windows version.
          }
        }
        if (retrieval == nullptr) {
          retrieval = create ? KeyCredentialManager::RequestCreateAsync(
                                   kCredentialName, KeyCredentialCreationOption::ReplaceExisting)
                                   .get()
                             : KeyCredentialManager::OpenAsync(kCredentialName).get();
        }
        if (retrieval.Status() != KeyCredentialStatus::Success) {
          finish();
          // No credential (removed, or Hello was reset): the stored secret is useless now.
          if (retrieval.Status() == KeyCredentialStatus::NotFound) {
            outcome.ok = true;
            outcome.value = flutter::EncodableValue();
          } else {
            outcome.error_code = StatusName(retrieval.Status());
            outcome.error_message = "open/create status " + std::to_string(static_cast<int>(retrieval.Status()));
          }
          return outcome;
        }
        auto challenge =
            CryptographicBuffer::ConvertStringToBinary(kChallenge, BinaryStringEncoding::Utf8);
        auto credential = retrieval.Credential();
        winrt::Windows::Security::Credentials::KeyCredentialOperationResult signed_result{nullptr};
        if (bound) {
          if (auto with_window = credential.try_as<IKeyCredentialWithWindow>()) {
            try {
              signed_result = with_window.RequestSignForWindowAsync(window_id, challenge).get();
            } catch (const winrt::hresult_error&) {
              signed_result = nullptr;
            }
          }
        }
        if (signed_result == nullptr) signed_result = credential.RequestSignAsync(challenge).get();
        finish();
        if (signed_result.Status() != KeyCredentialStatus::Success) {
          outcome.error_code = StatusName(signed_result.Status());
          outcome.error_message = "sign status " + std::to_string(static_cast<int>(signed_result.Status()));
          return outcome;
        }
        winrt::com_array<uint8_t> bytes;
        CryptographicBuffer::CopyToByteArray(signed_result.Result(), bytes);
        outcome.ok = true;
        outcome.value = flutter::EncodableValue(std::vector<uint8_t>(bytes.begin(), bytes.end()));
        return outcome;
      });
    } else if (method == "delete") {
      Run(std::move(result), [] {
        Outcome outcome;
        try {
          KeyCredentialManager::DeleteAsync(kCredentialName).get();
        } catch (...) {
          // Already gone.
        }
        outcome.ok = true;
        return outcome;
      });
    } else {
      result->NotImplemented();
    }
  });
}

WindowsSecurity::~WindowsSecurity() {
  channel_->SetMethodCallHandler(nullptr);
}

void WindowsSecurity::Run(Result result, std::function<Outcome()> work) {
  WPARAM id;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    id = next_id_++;
    pending_[id] = {std::move(result), Outcome{}};
  }
  // WinRT's blocking .get() is not allowed on the UI thread; the result comes back as a message.
  std::thread([this, id, work = std::move(work)] {
    winrt::init_apartment(winrt::apartment_type::multi_threaded);
    Outcome outcome;
    try {
      outcome = work();
    } catch (const winrt::hresult_error& error) {
      outcome.ok = false;
      outcome.error_code = "failed";
      outcome.error_message = Hex(error.code()) + " " + winrt::to_string(error.message());
    } catch (...) {
      outcome.ok = false;
      outcome.error_code = "failed";
    }
    {
      std::lock_guard<std::mutex> lock(mutex_);
      auto it = pending_.find(id);
      if (it != pending_.end()) it->second.second = std::move(outcome);
    }
    ::PostMessage(window_, kResultMessage, id, 0);
    winrt::uninit_apartment();
  }).detach();
}

bool WindowsSecurity::HandleMessage(UINT message, WPARAM wparam, LPARAM) {
  if (message != kResultMessage) return false;
  std::pair<Result, Outcome> entry;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    auto it = pending_.find(wparam);
    if (it == pending_.end()) return true;
    entry = std::move(it->second);
    pending_.erase(it);
  }
  auto& [result, outcome] = entry;
  if (outcome.ok) {
    result->Success(outcome.value);
  } else {
    result->Error(outcome.error_code, outcome.error_message);
  }
  return true;
}
