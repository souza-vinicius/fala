// Transcreve com o TinyASR, já carregado, um WAV por linha da entrada padrão.
// Uso: tinyasr <modelo.tzf> <silero_vad.onnx>
// Escreve "pronto" ao terminar a carga. Para cada caminho recebido, escreve numa linha
// uma lista JSON com os pedaços que a biblioteca devolve. O WAV é PCM de 16 bits, 16 kHz, mono.

#include "tinyasr.h"

#include <cstdint>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <string>
#include <vector>

#ifdef __APPLE__
#include <pthread.h>
#include <sys/sysctl.h>
#endif

namespace {

// Os núcleos de desempenho, como pede tinyasr.h. Fora do Mac, quatro.
std::uint32_t fast_cores() {
#ifdef __APPLE__
  int cores = 0;
  std::size_t size = sizeof cores;
  if (sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nullptr, 0) == 0 && cores > 0) {
    return static_cast<std::uint32_t>(cores);
  }
#endif
  return 4;
}

template <typename T>
T read_at(const std::string& bytes, std::size_t at) {
  T value;
  std::memcpy(&value, bytes.data() + at, sizeof value);
  return value;
}

bool read_wav(const std::string& path, std::vector<float>& samples) {
  std::ifstream in(path, std::ios::binary);
  const std::string bytes{std::istreambuf_iterator<char>(in), {}};
  if (bytes.size() < 12 || bytes.compare(0, 4, "RIFF") != 0 || bytes.compare(8, 4, "WAVE") != 0) return false;
  bool format_ok = false;
  std::size_t at = 12;
  while (at + 8 <= bytes.size()) {
    const auto id = bytes.substr(at, 4);
    std::size_t size = read_at<std::uint32_t>(bytes, at + 4);
    at += 8;
    if (size > bytes.size() - at) size = bytes.size() - at;
    if (id == "fmt " && size >= 16) {
      format_ok = read_at<std::uint16_t>(bytes, at + 2) == 1 && read_at<std::uint32_t>(bytes, at + 4) == 16000 &&
                  read_at<std::uint16_t>(bytes, at + 14) == 16;
    }
    if (id == "data") {
      samples.resize(size / 2);
      for (std::size_t i = 0; i < samples.size(); ++i) {
        samples[i] = static_cast<float>(read_at<std::int16_t>(bytes, at + i * 2)) / 32768.0f;
      }
      return format_ok;
    }
    at += size + size % 2;
  }
  return false;
}

}  // namespace

int main(int argc, char** argv) {
  if (argc != 3) {
    std::cerr << "uso: tinyasr <modelo.tzf> <silero_vad.onnx>\n";
    return 2;
  }
#ifdef __APPLE__
  pthread_set_qos_class_self_np(QOS_CLASS_USER_INITIATED, 0);
#endif
  char error[512] = {};
  auto* models = tinyasr_load_file(argv[1], argv[2], error, sizeof error);
  if (models == nullptr) {
    std::cerr << "o TinyASR não carregou: " << error << '\n';
    return 1;
  }
  tinyasr_set_threads(models, fast_cores());
  std::cout << "pronto" << std::endl;

  std::string path;
  while (std::getline(std::cin, path)) {
    std::vector<float> samples;
    if (!read_wav(path, samples)) {
      std::cerr << "WAV fora do formato (PCM de 16 bits, 16 kHz, mono): " << path << '\n';
      return 1;
    }
    auto* file = tinyasr_file_new(models, "pt", 0, error, sizeof error);
    if (file == nullptr) {
      std::cerr << "o TinyASR recusou a transcrição: " << error << '\n';
      return 1;
    }
    tinyasr_file_push(file, samples.data(), samples.size());
    tinyasr_file_finish(file);
    std::string pieces;
    while (const char* piece = tinyasr_file_next(file)) {
      if (!pieces.empty()) pieces += ',';
      pieces += piece;
    }
    tinyasr_file_free(file);
    std::cout << '[' << pieces << ']' << std::endl;
  }
  tinyasr_free(models);
}
