#pragma once

#include "fala/types.hpp"

#include <cstddef>
#include <string>

namespace fala {

class Limits {
 public:
  static Limits read(const std::string& path);
  Duration prazo() const { return prazo_; }
  std::size_t teto() const { return teto_; }
  std::size_t card() const { return card_; }
  Duration show_remaining() const { return show_remaining_; }
  Duration ceiling() const { return ceiling_; }

 private:
  Duration prazo_{};
  std::size_t teto_ = 0;
  std::size_t card_ = 0;
  Duration show_remaining_{};
  Duration ceiling_{};
};

}  // namespace fala
