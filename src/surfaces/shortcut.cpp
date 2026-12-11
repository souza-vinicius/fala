#include "surfaces/shortcut.hpp"

namespace fala {

Picture shortcut_edge(Top& top, Key key, Edge edge, Instant now) {
  return top.gesture(Source::from_key(key), edge, now);
}

Picture tap_key(Top& top, Key key, Edge edge, Instant now) {
  return shortcut_edge(top, key, edge, now);
}

Picture tap_escape(Top& top, Instant now) { return top.cancel(now); }

Picture shortcut_chord(Top& top, Instant now) { return top.chord(now); }

bool swallowed(const Picture& picture) { return picture.consumed; }

}  // namespace fala
