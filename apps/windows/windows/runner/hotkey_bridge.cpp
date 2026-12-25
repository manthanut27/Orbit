#include "hotkey_bridge.h"

#include <cstdint>
#include <string>

namespace {

bool TryGetInt(const flutter::EncodableMap& map, const char* key, int* out) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return false;
  if (const auto* val32 = std::get_if<int32_t>(&it->second)) {
    *out = static_cast<int>(*val32);
    return true;
  }
  if (const auto* val64 = std::get_if<int64_t>(&it->second)) {
    *out = static_cast<int>(*val64);
    return true;
  }
  return false;
}

flutter::EncodableValue MakeStatusResult(const char* status, int error_code) {
  flutter::EncodableMap map;
  map[flutter::EncodableValue("status")] =
      flutter::EncodableValue(std::string(status));
  map[flutter::EncodableValue("errorCode")] =
      flutter::EncodableValue(error_code);
  return flutter::EncodableValue(map);
}

}  // namespace

HotkeyBridge::HotkeyBridge() = default;

HotkeyBridge::~HotkeyBridge() {
  Stop();
}

void HotkeyBridge::Register(HWND hwnd, flutter::BinaryMessenger* messenger) {
  if (channel_ || !hwnd || !messenger) return;

  hwnd_ = hwnd;
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "orbit/hotkeys",
      &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "registerHotkey") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          int id = 0;
          int modifiers = 0;
          int vk_code = 0;
          if (!args || !TryGetInt(*args, "id", &id) ||
              !TryGetInt(*args, "modifiers", &modifiers) ||
              !TryGetInt(*args, "vkCode", &vk_code)) {
            result->Success(MakeStatusResult("error", ERROR_INVALID_PARAMETER));
            return;
          }
          if (!hwnd_) {
            result->Success(MakeStatusResult("error", ERROR_INVALID_HANDLE));
            return;
          }

          // Re-register cleanly if this id was already registered by us.
          if (registered_ids_.count(id) > 0) {
            ::UnregisterHotKey(hwnd_, id);
            registered_ids_.erase(id);
          }

          const UINT win_mods = static_cast<UINT>(modifiers) | MOD_NOREPEAT;
          if (::RegisterHotKey(hwnd_, id, win_mods,
                               static_cast<UINT>(vk_code))) {
            registered_ids_.insert(id);
            result->Success(MakeStatusResult("registered", 0));
            return;
          }

          const DWORD err = ::GetLastError();
          if (err == ERROR_HOTKEY_ALREADY_REGISTERED) {
            result->Success(MakeStatusResult("conflict", static_cast<int>(err)));
            return;
          }
          result->Success(MakeStatusResult("error", static_cast<int>(err)));
          return;
        }

        if (call.method_name() == "unregisterHotkey") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          int id = 0;
          if (!args || !TryGetInt(*args, "id", &id)) {
            result->Success(flutter::EncodableValue(false));
            return;
          }
          if (hwnd_) {
            ::UnregisterHotKey(hwnd_, id);
          }
          registered_ids_.erase(id);
          result->Success(flutter::EncodableValue(true));
          return;
        }

        if (call.method_name() == "unregisterAll") {
          UnregisterAll();
          result->Success(flutter::EncodableValue(true));
          return;
        }

        result->NotImplemented();
      });
}

void HotkeyBridge::UnregisterAll() {
  if (hwnd_) {
    for (int id : registered_ids_) {
      ::UnregisterHotKey(hwnd_, id);
    }
  }
  registered_ids_.clear();
}

void HotkeyBridge::Stop() {
  UnregisterAll();
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
  hwnd_ = nullptr;
}

bool HotkeyBridge::HandleWmHotkey(WPARAM wparam) {
  const int id = static_cast<int>(wparam);
  if (!channel_ || registered_ids_.count(id) == 0) {
    return false;
  }

  flutter::EncodableMap payload;
  payload[flutter::EncodableValue("id")] = flutter::EncodableValue(id);
  channel_->InvokeMethod(
      "onHotkeyPressed",
      std::make_unique<flutter::EncodableValue>(payload));
  return true;
}
