#include "ports/permissions.hpp"

namespace fala {

std::set<Blocker> blockers_for(Source, Key, Key, bool microphone, bool accessibility) {
  std::set<Blocker> missing;
  if (!microphone) {
    missing.insert(Blocker::microphone);
  }
  if (!accessibility) {
    missing.insert(Blocker::accessibility);
  }
  return missing;
}

}  // namespace fala
