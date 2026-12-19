#include "ports/mic.hpp"

#include <AudioToolbox/AudioToolbox.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <mutex>
#include <string>
#include <stdexcept>
#include <utility>

extern "C" void fala_log_line(const char* line);

namespace fala {
namespace {

constexpr double kRate = 16000;

struct QueueState {
  std::mutex mutex;
  std::vector<unsigned char> bytes;
  AudioQueueRef queue = nullptr;
};

void on_buffer(void* user, AudioQueueRef queue, AudioQueueBufferRef buffer,
               const AudioTimeStamp*, UInt32, const AudioStreamPacketDescription*) {
  auto* state = static_cast<QueueState*>(user);
  auto* data = static_cast<const unsigned char*>(buffer->mAudioData);
  {
    std::lock_guard<std::mutex> lock(state->mutex);
    keep_captured(state->bytes, data, buffer->mAudioDataByteSize);
  }
  AudioQueueEnqueueBuffer(queue, buffer, 0, nullptr);
}

}  // namespace

void keep_captured(std::vector<unsigned char>& dest, const unsigned char* data, std::size_t size) {
  if (data == nullptr || size == 0) {
    return;
  }
  dest.insert(dest.end(), data, data + size);
}

constexpr std::size_t kFrameSamples = 480;  // 30 ms a 16 kHz
constexpr int kFrameMs = 30;
constexpr double kVoiceLoudDb = -35;
constexpr double kVoiceQuietDb = -50;
constexpr double kVoiceAboveFloorDb = 15;
constexpr int kMinSpeechMs = 300;
// A onda de Ouvindo: -55 dBFS é a barra mais baixa e -15 dBFS a mais alta.
constexpr double kLevelFloorDb = -55;
constexpr double kLevelTopDb = -15;

namespace {

double frame_db(const std::vector<unsigned char>& bytes, std::size_t frame) {
  double sum = 0;
  for (std::size_t index = 0; index < kFrameSamples; ++index) {
    const std::size_t at = (frame * kFrameSamples + index) * 2;
    const auto value = static_cast<std::int16_t>(static_cast<std::uint16_t>(bytes[at]) |
                                                 (static_cast<std::uint16_t>(bytes[at + 1]) << 8));
    sum += static_cast<double>(value) * static_cast<double>(value);
  }
  const double rms = std::sqrt(sum / static_cast<double>(kFrameSamples));
  return rms > 0 ? 20.0 * std::log10(rms / 32768.0) : -120.0;
}

}  // namespace

std::vector<float> voice_levels(const std::vector<unsigned char>& bytes, std::size_t count) {
  const std::size_t frames = bytes.size() / 2 / kFrameSamples;
  const std::size_t first = frames > count ? frames - count : 0;
  std::vector<float> levels;
  levels.reserve(frames - first);
  for (std::size_t frame = first; frame < frames; ++frame) {
    const double db = frame_db(bytes, frame);
    levels.push_back(static_cast<float>(std::clamp((db - kLevelFloorDb) / (kLevelTopDb - kLevelFloorDb), 0.0, 1.0)));
  }
  return levels;
}

AudioLevel measure_level(const Audio& audio) {
  AudioLevel level;
  const std::size_t samples = audio.bytes.size() / 2;
  const std::size_t frames = samples / kFrameSamples;
  if (frames == 0) {
    return level;
  }
  std::vector<double> db(frames);
  for (std::size_t frame = 0; frame < frames; ++frame) {
    db[frame] = frame_db(audio.bytes, frame);
  }
  std::vector<double> sorted = db;
  std::sort(sorted.begin(), sorted.end());
  level.floor_db = sorted[(sorted.size() - 1) / 5];
  level.peak_db = sorted.back();
  int voiced = 0;
  for (const double value : db) {
    if (value >= kVoiceLoudDb || (value >= kVoiceQuietDb && value >= level.floor_db + kVoiceAboveFloorDb)) {
      ++voiced;
    }
  }
  level.voiced_ms = voiced * kFrameMs;
  return level;
}

bool samples_silent(const Audio& audio) { return measure_level(audio).voiced_ms < kMinSpeechMs; }

struct DeviceMic::Recorder {
  QueueState state;
};

DeviceMic::DeviceMic() : recorder_(std::make_unique<Recorder>()) {}

DeviceMic::~DeviceMic() {
  if (recorder_ && recorder_->state.queue != nullptr) {
    AudioQueueStop(recorder_->state.queue, true);
    AudioQueueDispose(recorder_->state.queue, true);
  }
}

void DeviceMic::start() {
  if (recorder_->state.queue != nullptr) {
    AudioQueueStop(recorder_->state.queue, true);
    AudioQueueDispose(recorder_->state.queue, true);
    recorder_->state.queue = nullptr;
  }
  AudioStreamBasicDescription format{};
  format.mSampleRate = kRate;
  format.mFormatID = kAudioFormatLinearPCM;
  format.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
  format.mBitsPerChannel = 16;
  format.mChannelsPerFrame = 1;
  format.mFramesPerPacket = 1;
  format.mBytesPerFrame = 2;
  format.mBytesPerPacket = 2;
  AudioQueueRef queue = nullptr;
  const OSStatus created =
      AudioQueueNewInput(&format, on_buffer, &recorder_->state, nullptr, nullptr, 0, &queue);
  if (created != noErr || queue == nullptr) {
    throw std::runtime_error("microfone");
  }
  for (int index = 0; index < 3; ++index) {
    AudioQueueBufferRef buffer = nullptr;
    const OSStatus allocated = AudioQueueAllocateBuffer(queue, 4096, &buffer);
    if (allocated != noErr) {
      AudioQueueDispose(queue, true);
      throw std::runtime_error("microfone");
    }
    AudioQueueEnqueueBuffer(queue, buffer, 0, nullptr);
  }
  {
    std::lock_guard<std::mutex> lock(recorder_->state.mutex);
    recorder_->state.bytes.clear();
  }
  const OSStatus started = AudioQueueStart(queue, nullptr);
  if (started != noErr) {
    AudioQueueDispose(queue, true);
    throw std::runtime_error("microfone");
  }
  recorder_->state.queue = queue;
}

Audio DeviceMic::stop() {
  Audio audio;
  if (recorder_->state.queue == nullptr) {
    return audio;
  }
  AudioQueueStop(recorder_->state.queue, true);
  AudioQueueDispose(recorder_->state.queue, true);
  recorder_->state.queue = nullptr;
  std::lock_guard<std::mutex> lock(recorder_->state.mutex);
  audio.bytes = std::move(recorder_->state.bytes);
  recorder_->state.bytes.clear();
  return audio;
}

std::vector<float> DeviceMic::levels(std::size_t count) {
  std::lock_guard<std::mutex> lock(recorder_->state.mutex);
  if (recorder_->state.queue == nullptr) {
    return {};
  }
  return voice_levels(recorder_->state.bytes, count);
}

bool DeviceMic::silent(const Audio& audio) {
  const auto level = measure_level(audio);
  // Só números: nenhum som nem texto sai daqui.
  const std::string line = "Fala! nível da tomada: ruído " + std::to_string(std::lround(level.floor_db)) +
                           " dB, pico " + std::to_string(std::lround(level.peak_db)) + " dB, voz " +
                           std::to_string(level.voiced_ms) + " ms";
  fala_log_line(line.c_str());
  return level.voiced_ms < kMinSpeechMs;
}

}  // namespace fala
