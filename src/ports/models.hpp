#pragma once

#include "fala/ports.hpp"

#include <cstdint>
#include <filesystem>
#include <functional>
#include <memory>
#include <string>

namespace fala {

struct ModelSpec {
  std::filesystem::path weights;
  std::filesystem::path projector;
  std::uint64_t weights_bytes = 0;
  std::uint64_t projector_bytes = 0;
  std::string weights_url;
  std::string projector_url;
  std::string weights_sha256;
  std::string projector_sha256;
};

class LocalModels : public Models {
 public:
  explicit LocalModels(ModelSpec spec);
  ~LocalModels() override;
  bool ready() override;
  FetchStart fetch() override;
  ModelProgress progress() override;
  void watch(std::function<void()> changed) override;
  void cancel();

 private:
  struct Body;
  std::unique_ptr<Body> body_;
};

ModelSpec named_model(const std::filesystem::path& directory);

}  // namespace fala
