#include "fala/ports.hpp"

namespace fala {

std::optional<PlainText> accept_plain(std::string text) {
  if (text.empty() || text.find('<') != std::string::npos) {
    return std::nullopt;
  }
  return PlainText{std::move(text)};
}

}  // namespace fala
