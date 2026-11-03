#include "ports/models.hpp"

#include <cstdlib>
#include <cstdlib>
#include <fstream>
#include <utility>

namespace fala {
namespace {

constexpr std::uint64_t kWeightsBytes = 4590807392ULL;
constexpr std::uint64_t kProjectorBytes = 991552256ULL;
constexpr const char* kWeightsName = "gemma-4-E4B-it-Q4_0.gguf";
constexpr const char* kProjectorName = "mmproj-gemma-4-E4B-it-BF16.gguf";
constexpr const char* kWeightsUrl =
    "https://huggingface.co/ggml-org/gemma-4-E4B-it-GGUF/resolve/main/gemma-4-E4B-it-Q4_0.gguf";
constexpr const char* kProjectorUrl =
    "https://huggingface.co/ggml-org/gemma-4-E4B-it-GGUF/resolve/main/mmproj-gemma-4-E4B-it-BF16.gguf";

}  // namespace

LocalModels::LocalModels(ModelSpec spec, Download download)
    : spec_(std::move(spec)), download_(std::move(download)) {
  progress_.kind = ready() ? ModelProgressKind::ready : ModelProgressKind::fetching;
  progress_.fraction = progress_.kind == ModelProgressKind::ready ? 1 : 0;
}

bool LocalModels::file_ready(const std::filesystem::path& path, std::uint64_t bytes) const {
  std::error_code error;
  const auto size = std::filesystem::file_size(path, error);
  return !error && size == bytes;
}

bool LocalModels::ready() {
  return file_ready(spec_.weights, spec_.weights_bytes) &&
         file_ready(spec_.projector, spec_.projector_bytes);
}

bool LocalModels::pull_one(const std::string& url, const std::filesystem::path& path, std::uint64_t bytes) {
  if (file_ready(path, bytes)) {
    return true;
  }
  std::filesystem::create_directories(path.parent_path());
  const auto partial = path.string() + ".parcial";
  if (!download_(url, partial)) {
    return false;
  }
  if (!file_ready(partial, bytes)) {
    return false;
  }
  std::filesystem::rename(partial, path);
  return true;
}

FetchStart LocalModels::fetch() {
  if (ready()) {
    progress_.kind = ModelProgressKind::ready;
    progress_.fraction = 1;
    return FetchStart::already;
  }
  progress_.kind = ModelProgressKind::fetching;
  progress_.fraction = 0;
  if (!pull_one(spec_.weights_url, spec_.weights, spec_.weights_bytes) ||
      !pull_one(spec_.projector_url, spec_.projector, spec_.projector_bytes)) {
    progress_.kind = ModelProgressKind::failed;
    return FetchStart::failed;
  }
  progress_.kind = ModelProgressKind::ready;
  progress_.fraction = 1;
  return FetchStart::started;
}

ModelProgress LocalModels::progress() { return progress_; }

ModelSpec named_model(const std::filesystem::path& directory) {
  ModelSpec spec;
  spec.weights = directory / kWeightsName;
  spec.projector = directory / kProjectorName;
  spec.weights_bytes = kWeightsBytes;
  spec.projector_bytes = kProjectorBytes;
  spec.weights_url = kWeightsUrl;
  spec.projector_url = kProjectorUrl;
  return spec;
}

std::vector<std::string> curl_fetch_args(const std::string& url, const std::filesystem::path& dest) {
  return {"curl", "-fL", "--continue-at", "-", "-o", dest.string(), url};
}

Download curl_download() {
  return [](const std::string& url, const std::filesystem::path& dest) {
    const auto args = curl_fetch_args(url, dest);
    std::string command;
    for (const auto& arg : args) {
      if (!command.empty()) {
        command.push_back(' ');
      }
      if (!arg.empty() && arg.front() == '-') {
        command += arg;
      } else {
        command += "'" + arg + "'";
      }
    }
    return std::system(command.c_str()) == 0;
  };
}

}  // namespace fala
