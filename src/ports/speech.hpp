#pragma once

#include "fala/ports.hpp"

#include <filesystem>
#include <memory>
#include <string>

namespace fala {

Transcript transcript_of_output(const std::string& output);

class WhisperSpeech : public Speech {
 public:
  // sha256 é o hash da revisão fixada. Um arquivo que não bate não chega ao parser do modelo.
  WhisperSpeech(std::filesystem::path weights, std::string sha256);
  ~WhisperSpeech() override;
  void shutdown();
  void transcribe(Audio audio, Cancel cancel, std::function<void(TakeId, Transcript)> done) override;
  void abandon(Cancel cancel) override;
  void preload() override;
  int loads() const;
  bool refused() const;
  double load_seconds() const;
  std::string last_raw() const;

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

}  // namespace fala
