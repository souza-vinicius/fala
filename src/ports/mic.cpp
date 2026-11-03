#include "ports/mic.hpp"

#include <AudioToolbox/AudioToolbox.h>

#include <mutex>
#include <stdexcept>
#include <utility>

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

bool samples_silent(const Audio& audio) {
  for (const auto byte : audio.bytes) {
    if (byte != 0) {
      return false;
    }
  }
  return true;
}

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

bool DeviceMic::silent(const Audio& audio) { return samples_silent(audio); }

}  // namespace fala
