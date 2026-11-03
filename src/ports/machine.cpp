#include "ports/machine.hpp"

namespace fala {

Machine::Machine(std::filesystem::path model_dir, std::filesystem::path binary, std::filesystem::path tray_dir,
                 std::string pasteboard_name)
    : pasteboard(std::move(pasteboard_name)),
      speech(std::move(binary), named_model(model_dir).weights, named_model(model_dir).projector),
      models(named_model(std::move(model_dir)), curl_download()),
      permissions(right_option_key()),
      clips(std::move(tray_dir)),
      shortcut(right_option_key()) {
  pasteboard.on_paste([] { post_field_paste(); });
}

Deps Machine::deps() {
  Deps out;
  out.mic = &mic;
  out.field = &field;
  out.pasteboard = &pasteboard;
  out.speech = &speech;
  out.models = &models;
  out.permissions = &permissions;
  out.clips = &clips;
  out.clock = &clock;
  out.default_shortcut = shortcut;
  return out;
}

}  // namespace fala
