#include "fala/engine.hpp"
#include "fala/root.hpp"

namespace fala {

struct Surfaces::Impl {
  explicit Impl(Deps deps, Draw draw) : engine(deps, std::move(draw)) {}
  Engine engine;
};

Surfaces open(Deps deps, Draw draw) {
  Surfaces surfaces;
  surfaces.impl = std::make_shared<Surfaces::Impl>(deps, std::move(draw));
  return surfaces;
}

Top& Surfaces::top() const { return impl->engine; }

TrayWindow& Surfaces::window() const { return impl->engine; }

Gate& Surfaces::gate() const { return impl->engine; }

}  // namespace fala
