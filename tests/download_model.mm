#include "ports/models.hpp"

#include <CommonCrypto/CommonDigest.h>
#include <CoreFoundation/CoreFoundation.h>
#include <dispatch/dispatch.h>
#include <pthread.h>

#include <atomic>
#include <chrono>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <limits>
#include <spawn.h>
#include <stdexcept>
#include <string>
#include <unistd.h>
#include <vector>

#include <signal.h>
#include <sys/wait.h>

extern char** environ;

namespace {

int g_fails = 0;

void check(bool ok, const char* text) {
  if (!ok) {
    std::cerr << "FAIL " << text << "\n";
    ++g_fails;
  }
}

std::string sha256_bytes(const std::filesystem::path& path) {
  std::ifstream in(path, std::ios::binary);
  CC_SHA256_CTX ctx;
  CC_SHA256_Init(&ctx);
  char buffer[1 << 16];
  while (in) {
    in.read(buffer, sizeof buffer);
    if (in.gcount() > 0) {
      CC_SHA256_Update(&ctx, buffer, static_cast<CC_LONG>(in.gcount()));
    }
  }
  unsigned char digest[CC_SHA256_DIGEST_LENGTH];
  CC_SHA256_Final(digest, &ctx);
  static const char* hex = "0123456789abcdef";
  std::string out(CC_SHA256_DIGEST_LENGTH * 2, '0');
  for (int index = 0; index < CC_SHA256_DIGEST_LENGTH; ++index) {
    out[static_cast<std::size_t>(index) * 2] = hex[digest[index] >> 4];
    out[static_cast<std::size_t>(index) * 2 + 1] = hex[digest[index] & 0xf];
  }
  return out;
}

void write_file(const std::filesystem::path& path, std::size_t count, unsigned char seed) {
  std::ofstream out(path, std::ios::binary);
  std::vector<char> block(1 << 16);
  std::size_t left = count;
  unsigned value = seed;
  while (left > 0) {
    const auto step = std::min(left, block.size());
    for (std::size_t index = 0; index < step; ++index) {
      block[index] = static_cast<char>(value);
      value = (value * 17 + 3) & 0xff;
    }
    out.write(block.data(), static_cast<std::streamsize>(step));
    left -= step;
  }
}

struct Server {
  pid_t pid = -1;
  int port = 0;

  Server() = default;
  Server(Server&& other) noexcept : pid(other.pid), port(other.port) { other.pid = -1; }
  Server(const Server&) = delete;
  Server& operator=(const Server&) = delete;
  Server& operator=(Server&&) = delete;

  ~Server() {
    if (pid > 0) {
      kill(pid, SIGTERM);
      waitpid(pid, nullptr, 0);
    }
  }
};

Server start_server(const std::filesystem::path& root, const std::filesystem::path& log) {
  int pipes[2];
  if (pipe(pipes) != 0) {
    throw std::runtime_error("pipe");
  }
  posix_spawn_file_actions_t actions;
  posix_spawn_file_actions_init(&actions);
  posix_spawn_file_actions_adddup2(&actions, pipes[1], STDOUT_FILENO);
  posix_spawn_file_actions_addclose(&actions, pipes[0]);
  const std::string root_text = root.string();
  const std::string log_text = log.string();
  char python[] = "python3";
  char script[] = "tests/model_http.py";
  char* argv[] = {python, script, const_cast<char*>(root_text.c_str()), const_cast<char*>(log_text.c_str()),
                  nullptr};
  Server server;
  const int spawned = posix_spawnp(&server.pid, python, &actions, nullptr, argv, environ);
  posix_spawn_file_actions_destroy(&actions);
  close(pipes[1]);
  if (spawned != 0) {
    close(pipes[0]);
    throw std::runtime_error("python");
  }
  std::string line;
  char byte = 0;
  const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(5);
  while (std::chrono::steady_clock::now() < deadline) {
    const auto got = read(pipes[0], &byte, 1);
    if (got == 0) {
      break;
    }
    if (got < 0) {
      continue;
    }
    if (byte == '\n') {
      break;
    }
    line.push_back(byte);
  }
  close(pipes[0]);
  if (line.rfind("port ", 0) != 0) {
    throw std::runtime_error("porta do servidor");
  }
  server.port = std::stoi(line.substr(5));
  return server;
}

fala::ModelSpec spec_for(const std::filesystem::path& dest, int port, const std::string& weights_sha,
                         const std::string& projector_sha, std::uint64_t weights_bytes, std::uint64_t projector_bytes) {
  fala::ModelSpec spec;
  spec.weights = dest / "weights";
  spec.projector = dest / "projector";
  spec.weights_bytes = weights_bytes;
  spec.projector_bytes = projector_bytes;
  spec.weights_url = "http://127.0.0.1:" + std::to_string(port) + "/weights";
  spec.projector_url = "http://127.0.0.1:" + std::to_string(port) + "/projector";
  spec.weights_sha256 = weights_sha;
  spec.projector_sha256 = projector_sha;
  return spec;
}

bool wait_until(fala::LocalModels& models, fala::ModelProgressKind kind, std::chrono::seconds budget,
                std::vector<double>* samples) {
  const auto deadline = std::chrono::steady_clock::now() + budget;
  double last = -1;
  while (std::chrono::steady_clock::now() < deadline) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
    const auto progress = models.progress();
    if (samples != nullptr) {
      if (last >= 0 && progress.fraction + 1e-9 < last) {
        check(false, "progresso voltou");
      }
      if (samples->empty() || progress.fraction > samples->back() + 1e-9) {
        samples->push_back(progress.fraction);
      }
      last = progress.fraction;
    }
    if (progress.kind == kind) {
      return true;
    }
    if (kind != fala::ModelProgressKind::failed && progress.kind == fala::ModelProgressKind::failed) {
      return false;
    }
  }
  return models.progress().kind == kind;
}

std::uint64_t bytes_of(const std::filesystem::path& path) {
  std::error_code error;
  if (!std::filesystem::is_regular_file(path, error)) {
    return 0;
  }
  return static_cast<std::uint64_t>(std::filesystem::file_size(path, error));
}

}  // namespace

int main() {
  signal(SIGPIPE, SIG_IGN);
  try {
    const auto root = std::filesystem::temp_directory_path() / "fala-download-teste";
    std::filesystem::remove_all(root);
    const auto served = root / "servido";
    const auto dest = root / "destino";
    std::filesystem::create_directories(served);
    std::filesystem::create_directories(dest);
    constexpr std::size_t kWeights = 3 * 1024 * 1024;
    constexpr std::size_t kProjector = 2 * 1024 * 1024;
    write_file(served / "weights", kWeights, 11);
    write_file(served / "projector", kProjector, 29);
    const auto weights_sha = sha256_bytes(served / "weights");
    const auto projector_sha = sha256_bytes(served / "projector");
    std::ofstream(served / "PACE_MS") << "80\n";
    const auto log = root / "pedidos";
    auto server = start_server(served, log);

    struct Probe {
      fala::LocalModels* models = nullptr;
      std::atomic<bool> ran{false};
      std::atomic<bool> during{false};
      std::atomic<bool> on_main{false};
      std::vector<double> painted;
    } probe;

    auto spec = spec_for(dest, server.port, weights_sha, projector_sha, kWeights, kProjector);
    fala::LocalModels models(spec);
    probe.models = &models;
    models.watch([&] {
      probe.on_main = pthread_main_np() != 0;
      const auto progress = models.progress();
      if (probe.painted.empty() || progress.fraction > probe.painted.back() + 1e-9) {
        probe.painted.push_back(progress.fraction);
      } else if (progress.fraction + 1e-9 < probe.painted.back()) {
        check(false, "cartão voltou");
      }
    });
    check(models.fetch() == fala::FetchStart::started, "download começou");
    dispatch_async_f(dispatch_get_main_queue(), &probe, [](void* context) {
      auto* probe = static_cast<Probe*>(context);
      const auto progress = probe->models->progress();
      probe->during = progress.kind == fala::ModelProgressKind::fetching && progress.fraction < 1;
      probe->ran = true;
    });
    std::vector<double> samples;
    const bool ready = wait_until(models, fala::ModelProgressKind::ready, std::chrono::seconds(30), &samples);
    check(probe.ran.load(), "tarefa da fila principal rodou");
    check(probe.during.load(), "fila principal rodou durante o download");
    check(ready, "download pronto");
    check(models.ready(), "arquivos prontos");
    check(models.progress().fraction == 1, "fração 1");
    check(samples.size() >= 2, "progresso cresceu");
    check(!probe.painted.empty(), "cartão recebeu fração");
    check(probe.on_main.load(), "cartão na thread principal");
    if (!probe.painted.empty()) {
      check(probe.painted.back() == 1, "cartão chegou a 1");
    }
    check(sha256_bytes(dest / "weights") == weights_sha, "hash do peso");
    check(sha256_bytes(dest / "projector") == projector_sha, "hash do projetor");
    check(models.fetch() == fala::FetchStart::already, "já estava pronto");

    std::filesystem::remove_all(dest);
    std::filesystem::create_directories(dest);
    std::filesystem::remove(served / "PACE_MS");
    std::ofstream(served / "DROP") << "700000\n";
    std::ofstream(log, std::ios::trunc).close();
    auto broken = spec_for(dest, server.port, weights_sha, projector_sha, kWeights, kProjector);
    fala::LocalModels again(broken);
    check(again.fetch() == fala::FetchStart::started, "retomada começou");
    const bool dropped = wait_until(again, fala::ModelProgressKind::failed, std::chrono::seconds(20), nullptr);
    const auto partial = dest / "weights.parcial";
    const auto kept = bytes_of(partial);
    check(dropped, "queda vira falha");
    check(!again.ready(), "parcial não libera");
    check(kept > 0, "parcial ficou");
    check(!std::filesystem::exists(dest / "weights"), "arquivo final não nasceu na queda");
    std::filesystem::remove(served / "DROP");
    std::ofstream(log, std::ios::trunc).close();
    check(again.fetch() == fala::FetchStart::started, "tentar de novo");
    const bool resumed = wait_until(again, fala::ModelProgressKind::ready, std::chrono::seconds(20), nullptr);
    check(resumed, "retomada pronta");
    check(again.ready(), "retomada deixou pronto");
    std::ifstream requests(log);
    std::string record((std::istreambuf_iterator<char>(requests)), std::istreambuf_iterator<char>());
    const auto weights_range = "GET /weights Range:bytes=" + std::to_string(kept) + "-";
    check(record.find(weights_range) != std::string::npos, "Range a partir do parcial");
    check(record.find("GET /weights Range:bytes=0-") == std::string::npos, "não recomeçou do zero");
    check(record.find("GET /weights Range:-") == std::string::npos, "não pediu o peso inteiro");

    std::filesystem::remove_all(dest);
    std::filesystem::create_directories(dest);
    std::ofstream(served / "SWAP") << "1\n";
    auto swapped = spec_for(dest, server.port, weights_sha, projector_sha, kWeights, kProjector);
    fala::LocalModels mismatch(swapped);
    check(mismatch.fetch() == fala::FetchStart::started, "troca começou");
    check(wait_until(mismatch, fala::ModelProgressKind::failed, std::chrono::seconds(20), nullptr), "hash falha");
    check(!std::filesystem::exists(dest / "weights.parcial"), "parcial apagado");
    check(!std::filesystem::exists(dest / "weights"), "final não ficou");
    check(!mismatch.ready(), "troca não fica pronta");
    std::filesystem::remove(served / "SWAP");

    fala::ModelSpec huge = spec;
    huge.weights = dest / "enorme";
    huge.projector = dest / "enorme-proj";
    huge.weights_bytes = std::numeric_limits<std::uint64_t>::max() / 4;
    huge.projector_bytes = 1024;
    const auto before = bytes_of(log);
    fala::LocalModels nospace(huge);
    check(nospace.fetch() == fala::FetchStart::failed, "sem espaço falha na hora");
    check(nospace.progress().kind == fala::ModelProgressKind::failed, "sem espaço marca falha");
    check(bytes_of(log) == before, "sem espaço não abre a rede");

    std::filesystem::remove_all(dest);
    std::filesystem::create_directories(dest);
    std::ofstream(served / "PACE_MS") << "50\n";
    auto stopping = spec_for(dest, server.port, weights_sha, projector_sha, kWeights, kProjector);
    {
      fala::LocalModels live(stopping);
      check(live.fetch() == fala::FetchStart::started, "cancelar começou");
      const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(10);
      while (bytes_of(dest / "weights.parcial") == 0 && std::chrono::steady_clock::now() < deadline) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, true);
      }
      const auto held = bytes_of(dest / "weights.parcial");
      check(held > 0, "cancelar achou parcial");
      live.cancel();
      check(bytes_of(dest / "weights.parcial") >= held, "cancelar guardou o parcial");
    }

    std::filesystem::remove_all(root);
  } catch (const std::exception& error) {
    std::cerr << "FAIL " << error.what() << "\n";
    return 1;
  }
  if (g_fails != 0) {
    std::cerr << g_fails << " checks failed\n";
    return 1;
  }
  std::cout << "download ok. progresso, retomada, hash e thread principal.\n";
  return 0;
}
