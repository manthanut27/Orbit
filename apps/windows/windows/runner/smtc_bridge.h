#ifndef RUNNER_SMTC_BRIDGE_H_
#define RUNNER_SMTC_BRIDGE_H_

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <atomic>
#include <cstdint>
#include <mutex>
#include <queue>
#include <string>
#include <thread>
#include <vector>

struct SmtcSnapshot {
  bool available = false;
  bool is_playing = false;
  std::string title;
  std::string artist;
  std::string album;
  std::string source_app;
  std::vector<uint8_t> thumbnail;
};

// Background-threaded bridge to Windows GlobalSystemMediaTransportControls (SMTC).
// Exposes zero-token now-playing metadata and playback controls (Spotify, browsers,
// media players) over the "orbit/smtc" Flutter MethodChannel without blocking the
// Win32 UI thread.
class SmtcBridge {
 public:
  SmtcBridge();
  ~SmtcBridge();

  void Register(flutter::BinaryMessenger* messenger);
  void Stop();

 private:
  void WorkerLoop();
  SmtcSnapshot GetSnapshot() const;
  void EnqueueAction(const std::string& action);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  mutable std::mutex snapshot_mutex_;
  SmtcSnapshot snapshot_;

  std::mutex queue_mutex_;
  std::queue<std::string> action_queue_;

  std::atomic<bool> running_{false};
  std::thread worker_;
};

#endif  // RUNNER_SMTC_BRIDGE_H_
