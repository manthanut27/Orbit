#include "audio_capture_bridge.h"

#include <algorithm>
#include <cstring>

namespace {

void WriteLe16(std::vector<uint8_t>& out, size_t offset, uint16_t value) {
  out[offset] = static_cast<uint8_t>(value & 0xFF);
  out[offset + 1] = static_cast<uint8_t>((value >> 8) & 0xFF);
}

void WriteLe32(std::vector<uint8_t>& out, size_t offset, uint32_t value) {
  out[offset] = static_cast<uint8_t>(value & 0xFF);
  out[offset + 1] = static_cast<uint8_t>((value >> 8) & 0xFF);
  out[offset + 2] = static_cast<uint8_t>((value >> 16) & 0xFF);
  out[offset + 3] = static_cast<uint8_t>((value >> 24) & 0xFF);
}

flutter::EncodableMap MakeStatusMap(const std::string& status,
                                    const std::string& message = "") {
  flutter::EncodableMap map;
  map[flutter::EncodableValue("status")] = flutter::EncodableValue(status);
  if (!message.empty()) {
    map[flutter::EncodableValue("message")] = flutter::EncodableValue(message);
  }
  return map;
}

}  // namespace

AudioCaptureBridge::AudioCaptureBridge() = default;

AudioCaptureBridge::~AudioCaptureBridge() {
  Stop();
}

void AudioCaptureBridge::Register(flutter::BinaryMessenger* messenger) {
  if (channel_ || !messenger) return;

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "orbit/audio_capture",
      &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto& method = call.method_name();
        if (method == "checkAvailability") {
          result->Success(flutter::EncodableValue(HandleCheckAvailability()));
          return;
        }
        if (method == "startCapture") {
          result->Success(flutter::EncodableValue(HandleStartCapture()));
          return;
        }
        if (method == "stopCapture") {
          result->Success(flutter::EncodableValue(HandleStopCapture()));
          return;
        }
        if (method == "cancelCapture") {
          result->Success(flutter::EncodableValue(HandleCancelCapture()));
          return;
        }
        result->NotImplemented();
      });
}

void AudioCaptureBridge::Stop() {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    CleanupLocked();
  }
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
}

flutter::EncodableMap AudioCaptureBridge::HandleCheckAvailability() const {
  const UINT device_count = waveInGetNumDevs();
  flutter::EncodableMap map;
  map[flutter::EncodableValue("status")] =
      flutter::EncodableValue(device_count > 0 ? "ok" : "micUnavailable");
  map[flutter::EncodableValue("available")] =
      flutter::EncodableValue(device_count > 0);
  map[flutter::EncodableValue("deviceCount")] =
      flutter::EncodableValue(static_cast<int>(device_count));
  if (device_count == 0) {
    map[flutter::EncodableValue("message")] =
        flutter::EncodableValue("No microphone device detected.");
  }
  return map;
}

flutter::EncodableMap AudioCaptureBridge::HandleStartCapture() {
  std::lock_guard<std::mutex> lock(mutex_);

  if (is_recording_) {
    return MakeStatusMap("error", "Audio capture is already active.");
  }

  if (waveInGetNumDevs() == 0) {
    return MakeStatusMap("micUnavailable", "No microphone device detected.");
  }

  CleanupLocked();

  WAVEFORMATEX format{};
  format.wFormatTag = WAVE_FORMAT_PCM;
  format.nChannels = kChannels;
  format.nSamplesPerSec = kSampleRate;
  format.wBitsPerSample = kBitsPerSample;
  format.nBlockAlign = (kChannels * kBitsPerSample) / 8;
  format.nAvgBytesPerSec = kSampleRate * format.nBlockAlign;
  format.cbSize = 0;

  MMRESULT open_res =
      waveInOpen(&wave_in_, WAVE_MAPPER, &format, 0, 0, CALLBACK_NULL);
  if (open_res != MMSYSERR_NOERROR || wave_in_ == nullptr) {
    wave_in_ = nullptr;
    return MakeStatusMap(MapMmErrorStatus(open_res),
                         MapMmErrorMessage(open_res));
  }

  // Pre-allocate and queue fixed chunks up front to avoid re-queuing inside
  // any driver callback and enforce a hard 30-second in-memory cap.
  chunks_.reserve(kChunkCount);
  for (size_t i = 0; i < kChunkCount; ++i) {
    auto chunk = std::make_unique<Chunk>();
    chunk->data.assign(kChunkBytes, uint8_t{0});
    chunk->header.lpData = reinterpret_cast<LPSTR>(chunk->data.data());
    chunk->header.dwBufferLength = static_cast<DWORD>(chunk->data.size());
    chunk->header.dwBytesRecorded = 0;
    chunk->header.dwFlags = 0;

    MMRESULT prep_res =
        waveInPrepareHeader(wave_in_, &chunk->header, sizeof(WAVEHDR));
    if (prep_res != MMSYSERR_NOERROR) {
      CleanupLocked();
      return MakeStatusMap(MapMmErrorStatus(prep_res),
                           MapMmErrorMessage(prep_res));
    }
    chunk->prepared = true;

    MMRESULT add_res =
        waveInAddBuffer(wave_in_, &chunk->header, sizeof(WAVEHDR));
    if (add_res != MMSYSERR_NOERROR) {
      CleanupLocked();
      return MakeStatusMap(MapMmErrorStatus(add_res),
                           MapMmErrorMessage(add_res));
    }
    chunks_.push_back(std::move(chunk));
  }

  MMRESULT start_res = waveInStart(wave_in_);
  if (start_res != MMSYSERR_NOERROR) {
    CleanupLocked();
    return MakeStatusMap(MapMmErrorStatus(start_res),
                         MapMmErrorMessage(start_res));
  }

  is_recording_ = true;
  return MakeStatusMap("ok");
}

flutter::EncodableMap AudioCaptureBridge::HandleStopCapture() {
  std::lock_guard<std::mutex> lock(mutex_);

  if (!is_recording_ || wave_in_ == nullptr) {
    CleanupLocked();
    return MakeStatusMap("empty", "No active audio capture.");
  }

  waveInStop(wave_in_);
  waveInReset(wave_in_);

  std::vector<uint8_t> pcm;
  size_t total_bytes = 0;
  for (const auto& chunk : chunks_) {
    if (!chunk) continue;
    total_bytes += std::min<size_t>(chunk->header.dwBytesRecorded,
                                    chunk->data.size());
  }
  total_bytes = std::min(total_bytes, kMaxPcmBytes);

  if (total_bytes > 0) {
    pcm.reserve(total_bytes);
    size_t remaining = total_bytes;
    for (const auto& chunk : chunks_) {
      if (!chunk || remaining == 0) continue;
      const size_t count = std::min<size_t>(
          remaining, std::min<size_t>(chunk->header.dwBytesRecorded,
                                      chunk->data.size()));
      if (count > 0) {
        pcm.insert(pcm.end(), chunk->data.begin(), chunk->data.begin() + count);
        remaining -= count;
      }
    }
  }

  CleanupLocked();

  if (pcm.empty()) {
    return MakeStatusMap("empty", "No audio was captured.");
  }

  const int duration_ms =
      static_cast<int>((static_cast<uint64_t>(pcm.size()) * 1000ULL) /
                       kBytesPerSecond);
  std::vector<uint8_t> wav = BuildWav(pcm);

  // Zero temporary PCM buffer before releasing.
  std::fill(pcm.begin(), pcm.end(), uint8_t{0});
  pcm.clear();

  flutter::EncodableMap map;
  map[flutter::EncodableValue("status")] = flutter::EncodableValue("ok");
  map[flutter::EncodableValue("wavBytes")] = flutter::EncodableValue(wav);
  map[flutter::EncodableValue("durationMs")] =
      flutter::EncodableValue(duration_ms);
  return map;
}

flutter::EncodableMap AudioCaptureBridge::HandleCancelCapture() {
  std::lock_guard<std::mutex> lock(mutex_);
  CleanupLocked();
  return MakeStatusMap("ok");
}

void AudioCaptureBridge::CleanupLocked() {
  if (wave_in_ != nullptr) {
    waveInStop(wave_in_);
    waveInReset(wave_in_);
    for (auto& chunk : chunks_) {
      if (chunk && chunk->prepared) {
        waveInUnprepareHeader(wave_in_, &chunk->header, sizeof(WAVEHDR));
        chunk->prepared = false;
      }
    }
    waveInClose(wave_in_);
    wave_in_ = nullptr;
  }

  // Explicitly zero all in-memory audio buffers before discarding.
  for (auto& chunk : chunks_) {
    if (chunk && !chunk->data.empty()) {
      std::fill(chunk->data.begin(), chunk->data.end(), uint8_t{0});
    }
  }
  chunks_.clear();
  is_recording_ = false;
}

std::vector<uint8_t> AudioCaptureBridge::BuildWav(
    const std::vector<uint8_t>& pcm) {
  constexpr size_t kHeaderSize = 44;
  const uint32_t data_size = static_cast<uint32_t>(pcm.size());
  const uint32_t byte_rate =
      kSampleRate * kChannels * (kBitsPerSample / 8);
  const uint16_t block_align = (kChannels * kBitsPerSample) / 8;

  std::vector<uint8_t> wav(kHeaderSize + data_size, 0);
  std::memcpy(wav.data(), "RIFF", 4);
  WriteLe32(wav, 4, 36 + data_size);
  std::memcpy(wav.data() + 8, "WAVE", 4);
  std::memcpy(wav.data() + 12, "fmt ", 4);
  WriteLe32(wav, 16, 16);
  WriteLe16(wav, 20, 1);  // PCM
  WriteLe16(wav, 22, kChannels);
  WriteLe32(wav, 24, kSampleRate);
  WriteLe32(wav, 28, byte_rate);
  WriteLe16(wav, 32, block_align);
  WriteLe16(wav, 34, kBitsPerSample);
  std::memcpy(wav.data() + 36, "data", 4);
  WriteLe32(wav, 40, data_size);
  if (data_size > 0) {
    std::memcpy(wav.data() + kHeaderSize, pcm.data(), data_size);
  }
  return wav;
}

std::string AudioCaptureBridge::MapMmErrorStatus(MMRESULT result) {
  switch (result) {
    case MMSYSERR_NODRIVER:
    case MMSYSERR_BADDEVICEID:
      return "micUnavailable";
    case MMSYSERR_ALLOCATED:
      return "error";
    case MMSYSERR_ERROR:
      return "permissionDenied";
    default:
      return "error";
  }
}

std::string AudioCaptureBridge::MapMmErrorMessage(MMRESULT result) {
  switch (result) {
    case MMSYSERR_NODRIVER:
    case MMSYSERR_BADDEVICEID:
      return "No microphone device is available.";
    case MMSYSERR_ALLOCATED:
      return "Microphone is already in use by another application.";
    case WAVERR_BADFORMAT:
      return "16kHz mono PCM capture is not supported by this microphone.";
    case MMSYSERR_ERROR:
      return "Microphone access was denied or unavailable. Check Windows Privacy settings.";
    default:
      return "Failed to initialize microphone capture.";
  }
}
