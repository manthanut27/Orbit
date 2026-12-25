#ifndef RUNNER_HOTKEY_BRIDGE_H_
#define RUNNER_HOTKEY_BRIDGE_H_

#include <windows.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <unordered_set>

// Win32 global hotkey bridge exposed over the "orbit/hotkeys" Flutter
// MethodChannel. Receives WM_HOTKEY on the runner window so Orbit can wake
// even when hidden in the system tray.
class HotkeyBridge {
 public:
  HotkeyBridge();
  ~HotkeyBridge();

  void Register(HWND hwnd, flutter::BinaryMessenger* messenger);
  void Stop();
  void UnregisterAll();
  bool HandleWmHotkey(WPARAM wparam);

 private:
  HWND hwnd_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::unordered_set<int> registered_ids_;
};

#endif  // RUNNER_HOTKEY_BRIDGE_H_
