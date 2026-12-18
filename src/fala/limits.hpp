#pragma once

#include "fala/types.hpp"

#include <chrono>
#include <cstddef>

namespace fala {

// Os números que a pessoa lê estão no PRD.
// A conferência do repositório falha se este arquivo divergir.
inline constexpr auto kPrazoHours = 24;
inline constexpr auto kTetoClips = 30;
inline constexpr auto kCardClips = 3;
inline constexpr auto kShowRemainingSeconds = 25;
inline constexpr auto kCeilingSeconds = 30;
inline constexpr auto kHoldMilliseconds = 300;
inline constexpr auto kUndoSeconds = 5;
inline constexpr auto kCopiedMilliseconds = 2600;

class Limits {
 public:
  Duration prazo() const { return std::chrono::hours(kPrazoHours); }
  std::size_t teto() const { return static_cast<std::size_t>(kTetoClips); }
  std::size_t card() const { return static_cast<std::size_t>(kCardClips); }
  Duration show_remaining() const { return std::chrono::seconds(kShowRemainingSeconds); }
  Duration ceiling() const { return std::chrono::seconds(kCeilingSeconds); }
  Duration hold() const { return std::chrono::milliseconds(kHoldMilliseconds); }
  Duration undo() const { return std::chrono::seconds(kUndoSeconds); }
  Duration copied() const { return std::chrono::milliseconds(kCopiedMilliseconds); }
};

}  // namespace fala
