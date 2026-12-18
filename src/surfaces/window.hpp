#pragma once

#include "fala/public.hpp"

#include <string>
#include <vector>

namespace fala {

TrayView window_view(TrayWindow& window, Instant now);
CopyResult window_copy(TrayWindow& window, ClipId id);
TrayView window_delete(TrayWindow& window, ClipId id, Instant now);
TrayView window_undo(TrayWindow& window, Instant now);
TrayView window_commit_delete(TrayWindow& window, Instant now);
TrayView window_shortcut(TrayWindow& window, Key key, Instant now);
std::vector<std::string> window_lines(const TrayView& view);
std::vector<Duration> window_remaining(const TrayView& view);

}  // namespace fala
