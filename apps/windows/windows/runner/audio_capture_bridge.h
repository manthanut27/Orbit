#ifndef RUNNER_AUDIO_CAPTURE_BRIDGE_H_
#define RUNNER_AUDIO_CAPTURE_BRIDGE_H_

#include <windows.h>
#include <mmsystem.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

// Pure Win32 (winmm.lib) in-memory microphone capture bridge.
// Exposes 16kHz, 16-bit signed mono PCM WAV capture (capped at 30 seconds)
// over the "orbit/audio_capture" Flutter MethodChannel.
//
// Privacy invariants:
// - In-memory only: zero disk/temp files are created.
// - Zero logging of audio buffers or waveform metadata.
// - Buffers are zeroed before release on stop/cancel/destroy.
class AudioCaptureBridge {
 public:
  static constexpr uint32_t kSampleRate = 16000;
  static constexpr uint16_t kBitsPerSample = 16;
  static constexpr uint16_t kChannels = 1;
  static constexpr uint32_t kMaxSeconds = 30;
  static constexpr uint32_t kChunkSeconds = 3;
  static constexpr size_t kChunkCount = kMaxSeconds / kChunkSeconds;
  static constexpr size_t kBytesPerSecond =
      kSampleRate * kChannels * (kBitsPerSample / 8);
  static constexpr size_t kChunkBytes = kBytesPerSecond * kChunkSeconds;
  static constexpr size_t kMaxPcmBytes = kBytesPerSecond * kMaxSeconds;

  AudioCaptureBridge();
  ~AudioCaptureBridge();

  AudioCaptureBridge(const AudioCaptureBridge&) = delete;
  AudioCaptureBridge& operator=(const AudioCaptureBridge&) = delete;

  void Register(flutter::BinaryMessenger* messenger);
  void Stop();

 private:
  struct Chunk {
    WAVEHDR header{};
    std::vector<uint8_t> data;
    bool prepared = false;
  };

  flutter::EncodableMap HandleCheckAvailability() const;
  flutter::EncodableMap HandleStartCapture();
  flutter::EncodableMap HandleStopCapture();
  flutter::EncodableMap HandleCancelCapture();

  void CleanupLocked();
  static std::vector<uint8_t> BuildWav(const std::vector<uint8_t>& pcm);
  static std::string MapMmErrorStatus(MMRESULT result);
  static std::string MapMmErrorMessage(MMRESULT result);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  mutable std::mutex mutex_;
  HWAVEIN wave_in_ = nullptr;
  bool is_recording_ = false;
  std::vector<std::unique_ptr<Chunk>> chunks_;
};

#endif  // RUNNER_AUDIO_CAPTURE_BRIDGE_H_
