#include "ports/permissions.hpp"

#include "fala/seams.hpp"

namespace fala {

std::set<Blocker> blockers_for(Source source, Key shortcut, Key right_option, bool microphone,
                               bool accessibility, bool input_monitoring) {
  if (source.kind == Source::Kind::key && !(shortcut == right_option)) {
    seam("input_monitoring");
  }
  std::set<Blocker> missing;
  if (!microphone) {
    missing.insert(Blocker::microphone);
  }
  if (!accessibility) {
    missing.insert(Blocker::accessibility);
  }
  if (source.kind == Source::Kind::key && !input_monitoring) {
    missing.insert(Blocker::input_monitoring);
  }
  return missing;
}

}  // namespace fala
