#pragma once

#include "fala/ports.hpp"

#include <cstdint>
#include <filesystem>
#include <functional>
#include <string>
#include <vector>

namespace fala {

struct ModelSpec {
  std::filesystem::path weights;
  std::filesystem::path projector;
  std::uint64_t weights_bytes = 0;
  std::uint64_t projector_bytes = 0;
  std::string weights_url;
  std::string projector_url;
};

using Download = std::function<bool(const std::string& url, const std::filesystem::path& dest)>;

class LocalModels : public Models {
 public:
  LocalModels(ModelSpec spec, Download download);
  bool ready() override;
  FetchStart fetch() override;
  ModelProgress progress() override;

 private:
  bool file_ready(const std::filesystem::path& path, std::uint64_t bytes) const;
  bool pull_one(const std::string& url, const std::filesystem::path& path, std::uint64_t bytes);

  ModelSpec spec_;
  Download download_;
  ModelProgress progress_{};
};

ModelSpec named_model(const std::filesystem::path& directory);
std::vector<std::string> curl_fetch_args(const std::string& url, const std::filesystem::path& dest);
Download curl_download();

}  // namespace fala
