#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "audio_capture_bridge.h"
#include "hotkey_bridge.h"
#include "smtc_bridge.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Zero-token Windows SMTC media session bridge ("orbit/smtc").
  SmtcBridge smtc_bridge_;

  // Win32 global hotkey bridge ("orbit/hotkeys").
  HotkeyBridge hotkey_bridge_;

  // In-memory Win32 audio capture bridge ("orbit/audio_capture").
  AudioCaptureBridge audio_capture_bridge_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
