#pragma once

#include "fala/ports.hpp"

namespace fala {

std::set<Blocker> blockers_for(Source source, Key shortcut, Key right_option, bool microphone,
                               bool accessibility, bool input_monitoring);

Key right_option_key();

bool request_microphone();
bool request_accessibility();
bool request_input_monitoring();
void reveal_permission(Blocker blocker);

class SystemPermissions : public Permissions {
 public:
  explicit SystemPermissions(Key right_option);
  std::set<Blocker> missing(Source source, Key shortcut) override;

 private:
  Key right_option_;
};

}  // namespace fala
