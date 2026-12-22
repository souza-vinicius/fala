#pragma once

#include "fala/ports.hpp"

#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <functional>
#include <memory>
#include <string>

namespace fala {

struct ModelSpec {
  std::filesystem::path weights;
  std::uint64_t weights_bytes = 0;
  std::string weights_url;
  std::string weights_sha256;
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

// SHA-256 em hexadecimal minúsculo. Volta vazio se a leitura falha ou se stop pede para parar.
// sha256_open lê do ponto atual até o fim do arquivo já aberto e não o fecha.
std::string sha256_open(std::FILE* file, const std::function<bool()>& stop);
std::string sha256_file(const std::filesystem::path& path);
// Compara dois hashes sem diferenciar maiúsculas. Um lado vazio nunca bate.
bool same_hash(std::string left, std::string right);

}  // namespace fala
