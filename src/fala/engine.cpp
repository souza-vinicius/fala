#include "fala/engine.hpp"

#include <algorithm>
#include <utility>

namespace fala {
namespace {

bool newer(const Clip& a, const Clip& b) {
  if (a.born != b.born) {
    return a.born > b.born;
  }
  return a.id > b.id;
}

class Depth {
 public:
  explicit Depth(int& depth) : depth_(depth) { ++depth_; }
  ~Depth() { --depth_; }
  Depth(const Depth&) = delete;
  Depth& operator=(const Depth&) = delete;

 private:
  int& depth_;
};

}  // namespace

Engine::Engine(Deps deps, Draw draw)
    : deps_(deps), draw_(std::move(draw)), limits_(Limits::read("docs/prd.md")) {
  state_.shortcut = deps_.default_shortcut;
  state_.tray.clips = deps_.clips->load();
  if (deps_.clock != nullptr) {
    deps_.clock->every(std::chrono::seconds(1), [this](Instant now) {
      if (depth_ != 0) {
        return;
      }
      Depth depth(depth_);
      refresh_gate();
      advance(now);
      if (draw_) {
        draw_(picture(false, AccentQuiet{}));
      }
    });
  }
}

Picture Engine::gesture(Source source, Edge edge, Instant now) {
  Depth depth(depth_);
  advance(now);
  const Accent accent = AccentQuiet{};
  if (source.kind == Source::Kind::key && !listen_keys().count(source.key)) {
    auto pic = picture(false, accent);
    pic.consumed = false;
    return pic;
  }
  if (std::holds_alternative<PhaseWriting>(state_.phase)) {
    auto pic = picture(false, accent);
    pic.consumed = true;
    return pic;
  }
  if (auto* listening = std::get_if<PhaseListening>(&state_.phase)) {
    if (!(source == listening->origin)) {
      foreign_source(listening->origin, source);
    }
  }
  if (std::holds_alternative<PhaseIdle>(state_.phase) && edge == Edge::up) {
    auto pic = picture(false, accent);
    pic.consumed = true;
    return pic;
  }
  if (std::holds_alternative<PhaseIdle>(state_.phase) && edge == Edge::down) {
    auto missing = blockers(source);
    if (!missing.empty()) {
      gate_ = GateBlocked{missing};
      auto pic = picture(false, accent);
      pic.consumed = true;
      return pic;
    }
    auto captured = deps_.field->capture();
    if (std::holds_alternative<CapturePassword>(captured)) {
      state_.phase = PhaseIdle{NoticePassword{}};
      auto pic = picture(false, accent);
      pic.consumed = true;
      return pic;
    }
    deps_.mic->start();
    PhaseListening next;
    next.id = next_id_++;
    next.since = now;
    next.aim = std::get<Aim>(captured);
    next.origin = source;
    next.press = PressHolding{now};
    state_.phase = next;
    gate_ = GateClear{};
    auto pic = picture(true, accent);
    pic.consumed = true;
    return pic;
  }
  if (auto* listening = std::get_if<PhaseListening>(&state_.phase); listening && edge == Edge::down) {
    if (std::holds_alternative<PressArmed>(listening->press)) {
      end_listening(now);
    }
    auto pic = picture(false, accent);
    pic.consumed = true;
    return pic;
  }
  if (auto* listening = std::get_if<PhaseListening>(&state_.phase); listening && edge == Edge::up) {
    if (source.kind == Source::Kind::notch) {
      listening->press = PressArmed{};
    } else if (const auto* holding = std::get_if<PressHolding>(&listening->press)) {
      classify(holding->down_at, now);
    }
    auto pic = picture(false, accent);
    pic.consumed = true;
    return pic;
  }
  auto pic = picture(false, accent);
  pic.consumed = true;
  return pic;
}

Picture Engine::cancel(Instant now) {
  Depth depth(depth_);
  advance(now);
  if (std::holds_alternative<PhaseIdle>(state_.phase)) {
    return picture(false, AccentQuiet{});
  }
  if (std::holds_alternative<PhaseListening>(state_.phase)) {
    auto dropped = deps_.mic->stop();
    (void)dropped;
  } else if (auto* writing = std::get_if<PhaseWriting>(&state_.phase)) {
    if (const auto* handed = std::get_if<BufferHanded>(&writing->buffer)) {
      deps_.speech->abandon(handed->cancel);
    }
  }
  state_.phase = PhaseIdle{NoticeDiscarded{DiscardWhy::cancelled}};
  return picture(false, AccentQuiet{});
}

Picture Engine::cola(ClipId id, Instant now) {
  Depth depth(depth_);
  advance(now);
  if (std::holds_alternative<PhaseWriting>(state_.phase)) {
    return picture(false, AccentQuiet{});
  }
  const Clip* clip = find(id);
  if (clip == nullptr) {
    return picture(false, AccentQuiet{});
  }
  const PlainText text = clip->text;
  auto captured = deps_.field->capture();
  if (std::holds_alternative<CapturePassword>(captured)) {
    cola_into_password();
  }
  Accent accent = AccentQuiet{};
  switch (commit(text, std::get<Aim>(captured))) {
    case CommitEnd::delivered:
      accent = AccentPhrase{id};
      break;
    case CommitEnd::held:
      state_.phase = PhaseIdle{NoticeColaDidNotEnter{id}};
      break;
  }
  return picture(false, accent);
}

TrayView Engine::view(Instant now) {
  Depth depth(depth_);
  advance(now);
  TrayView out;
  out.shortcut = state_.shortcut;
  out.listen = listen_keys();
  for (const auto& clip : ranked(now)) {
    auto left = limits_.prazo() - age(now, clip.born);
    if (left < Duration::zero()) {
      left = Duration::zero();
    }
    out.rows.push_back(Row{clip, left});
  }
  return out;
}

CopyResult Engine::copy(ClipId id) {
  Depth depth(depth_);
  advance(now_);
  if (std::holds_alternative<PhaseWriting>(state_.phase)) {
    copy_while_writing(id);
  }
  const Clip* clip = find(id);
  if (clip == nullptr) {
    return CopyResult::missing;
  }
  deps_.pasteboard->replace(clip->text);
  return CopyResult::replaced;
}

TrayView Engine::erase(ClipId id, Instant now) {
  Depth depth(depth_);
  advance(now);
  auto& clips = state_.tray.clips;
  clips.erase(std::remove_if(clips.begin(), clips.end(),
                             [id](const Clip& clip) { return clip.id == id; }),
              clips.end());
  prune(now);
  return view(now);
}

TrayView Engine::set_shortcut(Key key, Instant now) {
  Depth depth(depth_);
  advance(now);
  state_.shortcut = key;
  return view(now);
}

Picture Engine::pull() {
  Depth depth(depth_);
  advance(now_);
  auto started = deps_.models->fetch();
  if (started == FetchStart::failed) {
    gate_ = GateFetchFailed{};
  } else {
    auto progress = deps_.models->progress();
    if (progress.kind == ModelProgressKind::failed) {
      gate_ = GateFetchFailed{};
    } else if (progress.kind == ModelProgressKind::ready) {
      gate_ = GateClear{};
    } else {
      gate_ = GateFetching{progress.fraction};
    }
  }
  return picture(false, AccentQuiet{});
}

FirstScreen Engine::first_screen() {
  Depth depth(depth_);
  advance(now_);
  auto missing = blockers(Source::from_key(state_.shortcut));
  const bool model = missing.count(Blocker::model) != 0;
  const bool permission = missing.count(Blocker::microphone) != 0 ||
                          missing.count(Blocker::accessibility) != 0 ||
                          missing.count(Blocker::input_monitoring) != 0;
  if (model && permission) {
    seam("first_screen");
  }
  auto paint = [&] {
    if (draw_) {
      draw_(picture(false, AccentQuiet{}));
    }
  };
  if (model) {
    gate_ = GateBlocked{{Blocker::model}};
    paint();
    return FirstScreen::model;
  }
  if (permission) {
    missing.erase(Blocker::model);
    gate_ = GateBlocked{std::move(missing)};
    paint();
    return FirstScreen::permissions;
  }
  return FirstScreen::none;
}

void Engine::refresh_gate() {
  if (!std::holds_alternative<GateBlocked>(gate_)) {
    return;
  }
  try {
    auto missing = blockers(Source::from_key(state_.shortcut));
    const bool model = missing.count(Blocker::model) != 0;
    const bool permission = missing.count(Blocker::microphone) != 0 ||
                            missing.count(Blocker::accessibility) != 0 ||
                            missing.count(Blocker::input_monitoring) != 0;
    if (model && permission) {
      return;
    }
    if (missing.empty()) {
      gate_ = GateClear{};
      return;
    }
    gate_ = GateBlocked{std::move(missing)};
  } catch (const OpenSeam&) {
  }
}

Picture Engine::picture(bool chime, Accent accent) const {
  Picture out;
  out.chime = chime;
  out.accent = accent;
  out.gate = gate_;
  out.listen = listen_keys();
  auto clips = state_.tray.clips;
  std::sort(clips.begin(), clips.end(), newer);
  const auto count = std::min(limits_.card(), clips.size());
  out.front.assign(clips.begin(), clips.begin() + static_cast<std::ptrdiff_t>(count));
  if (const auto* listening = std::get_if<PhaseListening>(&state_.phase)) {
    CardListening card;
    auto elapsed = age(now_, listening->since);
    if (elapsed >= limits_.show_remaining()) {
      auto left = limits_.ceiling() - elapsed;
      if (left < Duration::zero()) {
        left = Duration::zero();
      }
      card.remaining = RemainingLeft{left};
    } else {
      card.remaining = RemainingHidden{};
    }
    if (limits_.ceiling().count() > 0) {
      const auto span = static_cast<double>(limits_.ceiling().count());
      card.heard = std::min(1.0, static_cast<double>(elapsed.count()) / span);
    }
    out.card = card;
  } else if (std::holds_alternative<PhaseWriting>(state_.phase)) {
    out.card = CardWriting{};
  } else {
    out.card = CardIdle{std::get<PhaseIdle>(state_.phase).notice};
  }
  return out;
}

void Engine::advance(Instant now) {
  now_ = now;
  prune(now);
  if (const auto* listening = std::get_if<PhaseListening>(&state_.phase)) {
    if (age(now, listening->since) >= limits_.ceiling()) {
      end_listening(now);
    }
  }
}

void Engine::end_listening(Instant now) {
  auto* listening = std::get_if<PhaseListening>(&state_.phase);
  if (listening == nullptr) {
    return;
  }
  const TakeId id = listening->id;
  const Aim aim = listening->aim;
  Audio audio = deps_.mic->stop();
  if (deps_.mic->silent(audio)) {
    PhaseWriting writing;
    writing.id = id;
    writing.since = now;
    writing.aim = aim;
    writing.buffer = BufferHere{std::move(audio)};
    state_.phase = std::move(writing);
    silence_path(std::get<BufferHere>(std::get<PhaseWriting>(state_.phase).buffer).audio);
  }
  Cancel cancel{id};
  PhaseWriting writing;
  writing.id = id;
  writing.since = now;
  writing.aim = aim;
  writing.buffer = BufferHere{std::move(audio)};
  state_.phase = std::move(writing);
  Audio handed = std::move(std::get<BufferHere>(std::get<PhaseWriting>(state_.phase).buffer).audio);
  std::get<PhaseWriting>(state_.phase).buffer = BufferHanded{cancel};
  deps_.speech->transcribe(std::move(handed), cancel, [this](TakeId got, Transcript transcript) {
    on_transcript(got, std::move(transcript));
  });
}

void Engine::on_transcript(TakeId id, Transcript transcript) {
  auto* writing = std::get_if<PhaseWriting>(&state_.phase);
  if (writing == nullptr || writing->id != id) {
    return;
  }
  const Aim aim = writing->aim;
  if (transcript.kind == TranscriptKind::words && transcript.words) {
    const PlainText text = *transcript.words;
    admit(Clip{id, text, now_});
    if (commit(text, aim) == CommitEnd::delivered) {
      state_.phase = PhaseIdle{NoticeDelivered{id}};
    } else {
      state_.phase = PhaseIdle{NoticeHeld{id}};
    }
    prune(now_);
    if (depth_ == 0 && draw_) {
      draw_(picture(false, AccentState{}));
    }
    return;
  }
  if (transcript.kind == TranscriptKind::failed) {
    state_.phase = PhaseIdle{NoticeDiscarded{DiscardWhy::model_failed}};
  } else if (transcript.kind == TranscriptKind::nothing) {
    state_.phase = PhaseIdle{NoticeDiscarded{DiscardWhy::empty_audio}};
  } else {
    marks_path();
  }
  if (depth_ == 0 && draw_) {
    draw_(picture(false, AccentState{}));
  }
}

Engine::CommitEnd Engine::commit(const PlainText& text, const Aim& aim) {
  if (std::holds_alternative<AimNone>(aim)) {
    return CommitEnd::held;
  }
  const auto& field = std::get<AimField>(aim);
  if (field.read_back == ReadBack::impossible) {
    if (deps_.field->still(field.token) == Still::moved) {
      return CommitEnd::held;
    }
    const auto borrowed = deps_.pasteboard->borrow(text);
    if (borrowed == BorrowOutcome::restored || borrowed == BorrowOutcome::person_copied) {
      return CommitEnd::delivered;
    }
    return CommitEnd::held;
  }
  if (deps_.field->write_and_read_back(field.token, text) == WriteOutcome::confirmed) {
    return CommitEnd::delivered;
  }
  return CommitEnd::held;
}

void Engine::admit(Clip clip) {
  for (const auto& existing : state_.tray.clips) {
    if (existing.id == clip.id) {
      return;
    }
  }
  state_.tray.clips.push_back(std::move(clip));
}

const Clip* Engine::find(ClipId id) const {
  for (const auto& clip : state_.tray.clips) {
    if (clip.id == id) {
      return &clip;
    }
  }
  return nullptr;
}

void Engine::prune(Instant now) {
  auto& clips = state_.tray.clips;
  bool past = false;
  for (const auto& clip : clips) {
    if (age(now, clip.born) >= limits_.prazo()) {
      past = true;
    }
  }
  if (past && clips.size() > limits_.teto()) {
    same_instant_tie();
  }
  clips.erase(std::remove_if(clips.begin(), clips.end(),
                             [&](const Clip& clip) { return age(now, clip.born) >= limits_.prazo(); }),
              clips.end());
  std::sort(clips.begin(), clips.end(), newer);
  while (clips.size() > limits_.teto()) {
    clips.pop_back();
  }
  deps_.clips->replace_all(clips);
}

std::vector<Clip> Engine::ranked(Instant now) {
  prune(now);
  auto clips = state_.tray.clips;
  std::sort(clips.begin(), clips.end(), newer);
  return clips;
}

std::set<Blocker> Engine::blockers(Source source) const {
  auto missing = deps_.permissions->missing(source, state_.shortcut);
  if (!deps_.models->ready()) {
    missing.insert(Blocker::model);
  }
  return missing;
}

std::set<Key> Engine::listen_keys() const {
  std::set<Key> keys{state_.shortcut};
  if (const auto* listening = std::get_if<PhaseListening>(&state_.phase)) {
    if (listening->origin.kind == Source::Kind::key) {
      keys.insert(listening->origin.key);
    }
  }
  return keys;
}

Duration Engine::age(Instant now, Instant born) const {
  if (now < born) {
    return Duration::zero();
  }
  return std::chrono::duration_cast<Duration>(now - born);
}

}  // namespace fala
