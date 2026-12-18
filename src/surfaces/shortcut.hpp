#pragma once

#include "fala/public.hpp"

namespace fala {

Picture shortcut_edge(Top& top, Key key, Edge edge, Instant now);
Picture tap_key(Top& top, Key key, Edge edge, Instant now);
Picture tap_escape(Top& top, Instant now);
Picture shortcut_chord(Top& top, Instant now);
bool swallowed(const Picture& picture);

}  // namespace fala
