#include "surfaces/window.hpp"

namespace fala {

TrayView window_view(TrayWindow& window, Instant now) { return window.view(now); }

CopyResult window_copy(TrayWindow& window, ClipId id) { return window.copy(id); }

TrayView window_delete(TrayWindow& window, ClipId id, Instant now) {
  return window.erase(id, now);
}

TrayView window_undo(TrayWindow& window, Instant now) { return window.undo(now); }

TrayView window_commit_delete(TrayWindow& window, Instant now) {
  return window.commit_erase(now);
}

TrayView window_shortcut(TrayWindow& window, Key key, Instant now) {
  return window.set_shortcut(key, now);
}

std::vector<std::string> window_lines(const TrayView& view) {
  std::vector<std::string> lines;
  lines.reserve(view.rows.size());
  for (const auto& row : view.rows) {
    lines.push_back(row.clip.text.value());
  }
  return lines;
}

std::vector<Duration> window_remaining(const TrayView& view) {
  std::vector<Duration> left;
  left.reserve(view.rows.size());
  for (const auto& row : view.rows) {
    left.push_back(row.remaining);
  }
  return left;
}

}  // namespace fala
