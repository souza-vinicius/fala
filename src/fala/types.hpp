#pragma once

#include <chrono>
#include <cstdint>
#include <optional>
#include <set>
#include <string>
#include <variant>
#include <vector>

namespace fala {

using Instant = std::chrono::system_clock::time_point;
using Duration = std::chrono::milliseconds;

struct Key {
  std::uint64_t value = 0;
  friend bool operator==(Key a, Key b) { return a.value == b.value; }
  friend bool operator<(Key a, Key b) { return a.value < b.value; }
};

struct Source {
  enum class Kind { notch, key } kind = Kind::notch;
  Key key{};
  static Source notch() { return {}; }
  static Source from_key(Key key) { return {Kind::key, key}; }
  friend bool operator==(Source a, Source b) {
    return a.kind == b.kind && (a.kind == Kind::notch || a.key == b.key);
  }
};

enum class Edge { down, up };

class Speech;

class PlainText {
 public:
  const std::string& value() const { return value_; }
  bool operator==(const PlainText& other) const { return value_ == other.value_; }

 private:
  friend class Speech;
  friend std::optional<PlainText> accept_plain(std::string text);
  explicit PlainText(std::string value) : value_(std::move(value)) {}
  std::string value_;
};

using TakeId = std::uint64_t;
using ClipId = TakeId;

struct Clip {
  ClipId id = 0;
  PlainText text;
  Instant born{};
};

enum class DiscardWhy { cancelled, empty_audio, model_failed };

struct NoticeNone {};
struct NoticeDelivered {
  ClipId clip = 0;
};
struct NoticeHeld {
  ClipId clip = 0;
};
struct NoticeDiscarded {
  DiscardWhy why = DiscardWhy::cancelled;
};
struct NoticePassword {};
struct NoticeColaDidNotEnter {
  ClipId clip = 0;
};

using Notice = std::variant<NoticeNone, NoticeDelivered, NoticeHeld, NoticeDiscarded,
                            NoticePassword, NoticeColaDidNotEnter>;

struct RemainingHidden {};
struct RemainingLeft {
  Duration left{};
};
using Remaining = std::variant<RemainingHidden, RemainingLeft>;

struct CardListening {
  Remaining remaining;
  double heard = 0;
};
struct CardWriting {};
struct CardIdle {
  Notice notice;
};
using Card = std::variant<CardListening, CardWriting, CardIdle>;

struct AccentQuiet {};
struct AccentState {};
struct AccentPhrase {
  ClipId clip = 0;
};
using Accent = std::variant<AccentQuiet, AccentState, AccentPhrase>;

enum class Blocker { model, microphone, accessibility, input_monitoring };

struct GateClear {};
struct GateBlocked {
  std::set<Blocker> missing;
};
struct GateFetching {
  double fraction = 0;
  int minutes = -1;
};
struct GateFetchFailed {};
struct GateReady {};
using GateView = std::variant<GateClear, GateBlocked, GateFetching, GateFetchFailed, GateReady>;

struct Picture {
  Card card = CardIdle{};
  std::vector<Clip> front;
  Accent accent;
  bool chime = false;
  GateView gate;
  bool consumed = false;
  std::set<Key> listen;
  // Tamanho da bandeja inteira. `front` é só o prefixo que o cartão mostra.
  std::size_t tray_count = 0;
};

struct Row {
  Clip clip;
  Duration remaining{};
};

enum class TrayNotice { none, copied, erased };

struct TrayView {
  std::vector<Row> rows;
  Key shortcut{};
  std::set<Key> listen;
  TrayNotice notice = TrayNotice::none;
};

enum class CopyResult { replaced, missing };
enum class FirstScreen { model, permissions, none };

}  // namespace fala
