#pragma once

#include "fala/types.hpp"

#include <cstdint>
#include <optional>
#include <vector>

namespace fala {

enum class WriteOutcome { confirmed, failed, focus_moved, uncertain };
enum class BorrowOutcome { restored, person_copied, unrestorable };
enum class Still { here, moved };
enum class FetchStart { started, already, failed };
enum class ModelProgressKind { fetching, failed, ready };

struct ModelProgress {
  ModelProgressKind kind = ModelProgressKind::ready;
  double fraction = 0;
  // Minutos arredondados para cima. Negativo enquanto os primeiros 3 s não têm taxa.
  int minutes = -1;
};

struct FieldToken {
  std::uint64_t value = 0;
};

enum class ReadBack { possible, impossible };

struct AimField {
  FieldToken token{};
  ReadBack read_back = ReadBack::possible;
};
struct AimNone {};
using Aim = std::variant<AimField, AimNone>;

struct CapturePassword {};
using Capture = std::variant<CapturePassword, Aim>;

struct Audio {
  std::vector<unsigned char> bytes;
};

struct Cancel {
  std::uint64_t value = 0;
};

enum class TranscriptKind { words, nothing, failed, marks_only };

struct Transcript {
  TranscriptKind kind = TranscriptKind::failed;
  std::optional<PlainText> words;
};

struct PressHolding {
  Instant down_at{};
};
struct PressArmed {};
using Press = std::variant<PressHolding, PressArmed>;

struct BufferHere {
  Audio audio;
};
struct BufferHanded {
  Cancel cancel;
};
using Buffer = std::variant<BufferHere, BufferHanded>;

struct PhaseIdle {
  Notice notice;
};
struct PhaseListening {
  TakeId id = 0;
  Instant since{};
  Aim aim;
  Source origin;
  Press press;
};
struct PhaseWriting {
  TakeId id = 0;
  Instant since{};
  Aim aim;
  Buffer buffer;
};
using Phase = std::variant<PhaseIdle, PhaseListening, PhaseWriting>;

struct Tray {
  std::vector<Clip> clips;
};

struct State {
  Phase phase = PhaseIdle{};
  Key shortcut{};
  Tray tray;
};

}  // namespace fala
