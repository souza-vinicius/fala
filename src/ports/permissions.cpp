#include "ports/permissions.hpp"

namespace fala {

std::set<Blocker> blockers_for(Source source, Key, Key, bool microphone, bool accessibility,
                               bool input_monitoring) {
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
