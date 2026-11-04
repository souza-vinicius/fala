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

namespace {

double bezier(double u, double c1, double c2) {
  const double one = 1.0 - u;
  return 3 * one * one * u * c1 + 3 * one * u * u * c2 + u * u * u;
}

double ease_out(double amount) {
  if (amount <= 0) {
    return 0;
  }
  if (amount >= 1) {
    return 1;
  }
  double low = 0;
  double high = 1;
  for (int step = 0; step < 24; ++step) {
    const double mid = (low + high) / 2;
    if (bezier(mid, 0.0, 0.58) < amount) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return bezier((low + high) / 2, 0.0, 1.0);
}

}  // namespace

double insertion_flash_alpha(double seconds) {
  constexpr double total = 1.9;
  if (seconds <= 0) {
    return 0.22;
  }
  if (seconds >= total) {
    return 0;
  }
  const double progress = seconds / total;
  if (progress <= 0.55) {
    return 0.22 + (0.12 - 0.22) * ease_out(progress / 0.55);
  }
  return 0.12 * (1.0 - ease_out((progress - 0.55) / 0.45));
}

}  // namespace fala
