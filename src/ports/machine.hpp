#pragma once

#include "fala/ports.hpp"
#include "ports/disk.hpp"
#include "ports/field.hpp"
#include "ports/mic.hpp"
#include "ports/models.hpp"
#include "ports/pasteboard.hpp"
#include "ports/permissions.hpp"
#include "ports/speech.hpp"

#include <filesystem>

namespace fala {

class IdleClock : public Clock {
 public:
  void every(Duration, std::function<void(Instant)>) override {}
};

struct Machine {
  DeviceMic mic;
  AxField field;
  NsPasteboard pasteboard;
  MtmdSpeech speech;
  LocalModels models;
  SystemPermissions permissions;
  FileTray clips;
  IdleClock clock;
  Key shortcut;

  Machine(std::filesystem::path model_dir, std::filesystem::path binary, std::filesystem::path tray_dir,
          std::string pasteboard_name);
  Deps deps();
};

}  // namespace fala
