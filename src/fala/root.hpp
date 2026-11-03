#pragma once

#include "fala/ports.hpp"
#include "fala/public.hpp"

#include <functional>
#include <memory>

namespace fala {

using Draw = std::function<void(const Picture&)>;

struct Surfaces {
  struct Impl;
  std::shared_ptr<Impl> impl;
  Top& top() const;
  TrayWindow& window() const;
  Gate& gate() const;
};

Surfaces open(Deps deps, Draw draw);

}  // namespace fala
