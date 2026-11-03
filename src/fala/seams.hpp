#pragma once

#include "fala/internal.hpp"

#include <stdexcept>
#include <string>

namespace fala {

struct OpenSeam : std::runtime_error {
  explicit OpenSeam(const char* name) : std::runtime_error(std::string(name) + " sem corpo") {}
};

[[noreturn]] inline void seam(const char* name) { throw OpenSeam(name); }

enum class Span { short_span, long_span };
enum class Foreign { ignore, accept };

[[noreturn]] inline Span classify(Instant, Instant) { seam("classify"); }
[[noreturn]] inline Foreign foreign_source(Source, Source) { seam("foreign_source"); }
[[noreturn]] inline void silence_path(const Audio&) { seam("silence_path"); }
[[noreturn]] inline void marks_path() { seam("marks_path"); }
[[noreturn]] inline void cola_into_password() { seam("cola_into_password"); }
[[noreturn]] inline void copy_while_writing(ClipId) { seam("copy_while_writing"); }
[[noreturn]] inline void same_instant_tie() { seam("same_instant_tie"); }

}  // namespace fala
