#include "ports/disk.hpp"
#include "ports/machine.hpp"
#include "ports/models.hpp"

#include <chrono>
#include <cstdlib>
#include <filesystem>
#include <iostream>
#include <string>
#include <thread>

// O app guarda a Machine e o processo sai sem destruí-la. Este binário faz o mesmo.

int main(int argc, char** argv) {
  const bool during = argc > 1 && std::string(argv[1]) == "durante-a-carga";
  const char* home_env = std::getenv("HOME");
  if (home_env == nullptr || home_env[0] == '\0') {
    std::cerr << "exit_model: HOME ausente\n";
    return 2;
  }
  const auto models = fala::model_directory(home_env);
  const auto spec = fala::named_model(models);
  if (!std::filesystem::is_regular_file(spec.weights) || !std::filesystem::is_regular_file(spec.projector)) {
    std::cerr << "exit_model: modelo ausente\n";
    return 2;
  }
  const auto tray = std::filesystem::temp_directory_path() / "fala-exit-model";
  auto* machine = new fala::Machine(models, tray, "fala-exit-model");
  if (!during) {
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::minutes(3);
    while (machine->speech.loads() == 0) {
      if (std::chrono::steady_clock::now() > deadline) {
        std::cerr << "exit_model: a carga não terminou\n";
        std::_Exit(2);
      }
      std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }
    std::cerr << "exit_model: saindo com o modelo vivo\n";
  } else {
    std::cerr << "exit_model: saindo durante a carga\n";
  }
  (void)machine;
  std::exit(0);
}
