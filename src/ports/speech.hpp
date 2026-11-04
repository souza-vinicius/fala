#pragma once

#include "fala/ports.hpp"

#include <filesystem>
#include <memory>

namespace fala {

Transcript transcript_of_output(const std::string& output);

class MtmdSpeech : public Speech {
 public:
  MtmdSpeech(std::filesystem::path weights, std::filesystem::path projector);
  ~MtmdSpeech() override;
  void transcribe(Audio audio, Cancel cancel, std::function<void(TakeId, Transcript)> done) override;
  void abandon(Cancel cancel) override;
  int loads() const;
  double load_seconds() const;

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

}  // namespace fala
