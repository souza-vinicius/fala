#pragma once

#include "fala/public.hpp"

#include <vector>

namespace fala {

struct GateCopy {
  std::vector<const char*> lines;
  std::vector<Blocker> blockers;
  const char* control = "";
};

GateCopy paint_gate(const GateView& gate);

}  // namespace fala
