#include "smtc_bridge.h"

#include <windows.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.Control.h>
#include <winrt/Windows.Storage.Streams.h>

#include <chrono>

namespace {

using winrt::Windows::Media::Control::
    GlobalSystemMediaTransportControlsSession;
using winrt::Windows::Media::Control::
    GlobalSystemMediaTransportControlsSessionManager;
using winrt::Windows::Media::Control::
    GlobalSystemMediaTransportControlsSessionPlaybackStatus;

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return {};
  int size_needed = WideCharToMultiByte(
      CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
      nullptr, 0, nullptr, nullptr);
  if (size_needed <= 0) return {};
  std::string utf8(size_needed, '\0');
  WideCharToMultiByte(
      CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
      utf8.data(), size_needed, nullptr, nullptr);
  return utf8;
}

std::string HStringToUtf8(const winrt::hstring& value) {
  return WideToUtf8(std::wstring(value.c_str(), value.size()));
}

}  // namespace

SmtcBridge::SmtcBridge() = default;

SmtcBridge::~SmtcBridge() {
  Stop();
}

void SmtcBridge::Register(flutter::BinaryMessenger* messenger) {
  if (channel_ || !messenger) return;

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "orbit/smtc",
      &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "getCurrentMedia") {
          const SmtcSnapshot snap = GetSnapshot();
          flutter::EncodableMap map;
          map[flutter::EncodableValue("available")] =
              flutter::EncodableValue(snap.available);
          map[flutter::EncodableValue("isPlaying")] =
              flutter::EncodableValue(snap.is_playing);
          map[flutter::EncodableValue("title")] =
              flutter::EncodableValue(snap.title);
          map[flutter::EncodableValue("artist")] =
              flutter::EncodableValue(snap.artist);
          map[flutter::EncodableValue("album")] =
              flutter::EncodableValue(snap.album);
          map[flutter::EncodableValue("sourceApp")] =
              flutter::EncodableValue(snap.source_app);
          if (!snap.thumbnail.empty()) {
            map[flutter::EncodableValue("thumbnail")] =
                flutter::EncodableValue(snap.thumbnail);
          }
          result->Success(flutter::EncodableValue(map));
          return;
        }

        if (call.method_name() == "mediaAction") {
          const auto* action =
              std::get_if<std::string>(call.arguments());
          if (!action ||
              (*action != "play_pause" && *action != "next" &&
               *action != "previous")) {
            result->Success(flutter::EncodableValue(false));
            return;
          }
          EnqueueAction(*action);
          result->Success(flutter::EncodableValue(true));
          return;
        }

        result->NotImplemented();
      });

  running_.store(true);
  worker_ = std::thread(&SmtcBridge::WorkerLoop, this);
}

void SmtcBridge::Stop() {
  running_.store(false);
  if (worker_.joinable()) {
    worker_.join();
  }
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
}

SmtcSnapshot SmtcBridge::GetSnapshot() const {
  std::lock_guard<std::mutex> lock(snapshot_mutex_);
  return snapshot_;
}

void SmtcBridge::EnqueueAction(const std::string& action) {
  std::lock_guard<std::mutex> lock(queue_mutex_);
  if (action_queue_.size() < 8) {
    action_queue_.push(action);
  }
}

void SmtcBridge::WorkerLoop() {
  try {
    winrt::init_apartment(winrt::apartment_type::multi_threaded);
  } catch (...) {
    return;
  }

  GlobalSystemMediaTransportControlsSessionManager manager{nullptr};
  auto last_poll = std::chrono::steady_clock::now() - std::chrono::seconds(5);
  std::string cached_track_key;
  std::vector<uint8_t> cached_thumbnail;

  while (running_.load()) {
    // 1. Drain queued playback actions immediately for snappy responsiveness.
    std::string pending_action;
    {
      std::lock_guard<std::mutex> lock(queue_mutex_);
      if (!action_queue_.empty()) {
        pending_action = action_queue_.front();
        action_queue_.pop();
      }
    }

    try {
      if (!manager) {
        manager =
            GlobalSystemMediaTransportControlsSessionManager::RequestAsync()
                .get();
      }

      if (manager) {
        auto session = manager.GetCurrentSession();
        if (!pending_action.empty() && session) {
          if (pending_action == "play_pause") {
            session.TryTogglePlayPauseAsync().get();
          } else if (pending_action == "next") {
            session.TrySkipNextAsync().get();
          } else if (pending_action == "previous") {
            session.TrySkipPreviousAsync().get();
          }
          // Force immediate metadata refresh after a control command.
          last_poll = std::chrono::steady_clock::now() - std::chrono::seconds(5);
        }

        // 2. Refresh metadata roughly once per second.
        const auto now = std::chrono::steady_clock::now();
        if (now - last_poll >= std::chrono::milliseconds(1000)) {
          last_poll = now;
          SmtcSnapshot next;
          if (session) {
            next.available = true;
            next.source_app = HStringToUtf8(session.SourceAppUserModelId());

            auto playback = session.GetPlaybackInfo();
            if (playback) {
              next.is_playing =
                  playback.PlaybackStatus() ==
                  GlobalSystemMediaTransportControlsSessionPlaybackStatus::
                      Playing;
            }

            auto props = session.TryGetMediaPropertiesAsync().get();
            if (props) {
              next.title = HStringToUtf8(props.Title());
              next.artist = HStringToUtf8(props.Artist());
              next.album = HStringToUtf8(props.AlbumTitle());

              const std::string track_key = next.source_app + "|" + next.title +
                                            "|" + next.artist + "|" +
                                            next.album;
              if (track_key == cached_track_key) {
                next.thumbnail = cached_thumbnail;
              } else {
                cached_track_key.clear();
                cached_thumbnail.clear();
                try {
                  auto thumb_ref = props.Thumbnail();
                  if (thumb_ref) {
                    auto stream = thumb_ref.OpenReadAsync().get();
                    if (stream) {
                      const uint64_t size = stream.Size();
                      constexpr uint64_t kMaxThumbBytes = 2 * 1024 * 1024;
                      if (size > 0 && size <= kMaxThumbBytes) {
                        winrt::Windows::Storage::Streams::DataReader reader(
                            stream);
                        const uint32_t loaded =
                            reader.LoadAsync(static_cast<uint32_t>(size)).get();
                        if (loaded == static_cast<uint32_t>(size)) {
                          cached_thumbnail.resize(static_cast<size_t>(size));
                          reader.ReadBytes(cached_thumbnail);
                          cached_track_key = track_key;
                          next.thumbnail = cached_thumbnail;
                        }
                      }
                    }
                  }
                } catch (...) {
                  cached_thumbnail.clear();
                }
              }
            }
          }
          std::lock_guard<std::mutex> lock(snapshot_mutex_);
          snapshot_ = std::move(next);
        }
      }
    } catch (...) {
      // Transient WinRT/session reset; clear snapshot honestly and retry.
      manager = nullptr;
      cached_track_key.clear();
      cached_thumbnail.clear();
      std::lock_guard<std::mutex> lock(snapshot_mutex_);
      snapshot_ = SmtcSnapshot{};
    }

    std::this_thread::sleep_for(std::chrono::milliseconds(100));
  }

  winrt::uninit_apartment();
}
