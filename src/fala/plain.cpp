#include "fala/ports.hpp"

#include <chrono>
#include <cmath>

namespace fala {

std::optional<PlainText> accept_plain(std::string text) {
  if (text.empty() || text.find('<') != std::string::npos) {
    return std::nullopt;
  }
  return PlainText{std::move(text)};
}

int eta_minutes(std::chrono::milliseconds since_start, std::chrono::milliseconds sample, std::uint64_t gained,
                std::uint64_t left) {
  if (since_start < std::chrono::seconds(3) || sample <= std::chrono::milliseconds::zero() || gained == 0 || left == 0) {
    return -1;
  }
  const double seconds = std::chrono::duration<double>(sample).count();
  const double rate = static_cast<double>(gained) / seconds;
  const double remain = static_cast<double>(left) / rate;
  const int minutes = static_cast<int>(std::ceil(remain / 60.0));
  return minutes < 1 ? 1 : minutes;
}

}  // namespace fala
