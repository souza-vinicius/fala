#pragma once

#include "fala/ports.hpp"

#include <filesystem>
#include <memory>
#include <string>

namespace fala {

Transcript transcript_of_output(const std::string& output);

class MtmdSpeech : public Speech {
 public:
  MtmdSpeech(std::filesystem::path weights, std::filesystem::path projector);
  ~MtmdSpeech() override;
  void shutdown();
  void transcribe(Audio audio, Cancel cancel, std::function<void(TakeId, Transcript)> done) override;
  void abandon(Cancel cancel) override;
  void preload() override;
  int loads() const;
  double load_seconds() const;
  std::string last_raw() const;
  void set_thinking(bool enabled);

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

}  // namespace fala
