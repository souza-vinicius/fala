#pragma once

#include "fala/ports.hpp"

#include <filesystem>
#include <vector>

namespace fala {

std::filesystem::path tray_directory(const std::filesystem::path& home);
std::filesystem::path model_directory(const std::filesystem::path& home);

class FileTray : public ClipStore {
 public:
  explicit FileTray(std::filesystem::path directory);
  std::vector<Clip> load() override;
  void replace_all(const std::vector<Clip>& clips) override;

 private:
  std::filesystem::path directory_;
};

}  // namespace fala
