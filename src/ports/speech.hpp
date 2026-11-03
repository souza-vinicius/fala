#pragma once

#include "fala/ports.hpp"

#include <atomic>
#include <filesystem>
#include <memory>
#include <string>

namespace fala {

Transcript transcript_of_output(const std::string& output);

class MtmdSpeech : public Speech {
 public:
  MtmdSpeech(std::filesystem::path binary, std::filesystem::path weights, std::filesystem::path projector);
  ~MtmdSpeech();
  void transcribe(Audio audio, Cancel cancel, std::function<void(TakeId, Transcript)> done) override;
  void abandon(Cancel cancel) override;

 private:
  std::filesystem::path binary_;
  std::filesystem::path weights_;
  std::filesystem::path projector_;
  std::shared_ptr<std::atomic<int>> child_ = std::make_shared<std::atomic<int>>(-1);
  std::shared_ptr<std::atomic<bool>> alive_;
};

}  // namespace fala
