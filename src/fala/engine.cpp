#include "fala/engine.hpp"

#include <algorithm>
#include <mutex>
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

struct EngineLife {
  std::mutex mu;
  bool alive = true;
};

Engine::Engine(Deps deps, Draw draw)
    : deps_(deps), draw_(std::move(draw)), life_(std::make_shared<EngineLife>()) {
  state_.shortcut = deps_.default_shortcut;
  state_.tray.clips = deps_.clips->load();
  // O id da tomada vira o id do recorte. Ao reabrir, a numeração continua depois dos recortes
  // guardados, senão admit descarta o recorte novo por ter o mesmo id de um antigo.
  for (const auto& clip : state_.tray.clips) {
    next_id_ = std::max(next_id_, clip.id + 1);
  }
  if (deps_.models != nullptr) {
    deps_.models->watch([this, life = life_] {
      std::lock_guard<std::mutex> lock(life->mu);
      if (!life->alive) {
        return;
      }
      note_model();
    });
  }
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

Engine::~Engine() {
  std::lock_guard<std::mutex> lock(life_->mu);
  life_->alive = false;
  if (deps_.models != nullptr) {
    deps_.models->watch({});
  }
}

void Engine::note_model() {
  if (deps_.models == nullptr) {
    return;
  }
  const auto progress = deps_.models->progress();
  if (progress.kind == ModelProgressKind::fetching) {
    if (std::holds_alternative<GateFetching>(gate_)) {
      auto fraction = progress.fraction;
      if (const auto* fetching = std::get_if<GateFetching>(&gate_)) {
        if (fraction < fetching->fraction) {
          fraction = fetching->fraction;
        }
      }
      gate_ = GateFetching{fraction, progress.minutes};
    }
  } else if (progress.kind == ModelProgressKind::failed) {
    if (std::holds_alternative<GateFetching>(gate_)) {
      gate_ = GateFetchFailed{};
    }
  } else if (std::holds_alternative<GateFetching>(gate_) || std::holds_alternative<GateFetchFailed>(gate_)) {
    if (!model_armed_ && deps_.speech != nullptr) {
      model_armed_ = true;
      deps_.speech->preload();
    }
    gate_ = GateReady{};
  }
  if (depth_ != 0) {
    return;
  }
  Depth depth(depth_);
  if (draw_) {
    draw_(picture(false, AccentQuiet{}));
  }
}

void Engine::settle_ready() {
  if (!model_armed_ && deps_.speech != nullptr) {
    model_armed_ = true;
    deps_.speech->preload();
  }
  auto missing = blockers(Source::from_key(state_.shortcut));
  if (missing.empty()) {
    gate_ = GateClear{};
    return;
  }
  gate_ = GateBlocked{std::move(missing)};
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
  if (const auto* listening = std::get_if<PhaseListening>(&state_.phase)) {
    if (!(source == listening->origin)) {
      end_listening(now);
      auto pic = picture(false, accent);
      pic.consumed = true;
      return pic;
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
      if (missing.count(Blocker::model) != 0) {
        hold_permissions_ = false;
        gate_ = GateBlocked{{Blocker::model}};
      } else {
        hold_permissions_ = true;
        missing.erase(Blocker::model);
        gate_ = GateBlocked{std::move(missing)};
      }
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
      const auto down_at = holding->down_at;
      if (age(now, down_at) >= limits_.hold()) {
        end_listening(now);
      } else {
        listening->press = PressArmed{};
      }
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

Picture Engine::chord(Instant now) {
  Depth depth(depth_);
  advance(now);
  const auto* listening = std::get_if<PhaseListening>(&state_.phase);
  if (listening != nullptr && listening->origin.kind == Source::Kind::key &&
      std::holds_alternative<PressHolding>(listening->press)) {
    auto dropped = deps_.mic->stop();
    (void)dropped;
    state_.phase = PhaseIdle{NoticeNone{}};
  }
  auto pic = picture(false, AccentQuiet{});
  pic.consumed = false;
  return pic;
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
    if (std::holds_alternative<PhaseListening>(state_.phase)) {
      auto dropped = deps_.mic->stop();
      (void)dropped;
    }
    state_.phase = PhaseIdle{NoticePassword{}};
    return picture(false, AccentQuiet{});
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
  if (copy_flash_) {
    notice_ = TrayNotice::copied;
    notice_until_ = now + limits_.copied();
    copy_flash_ = false;
  } else if (notice_ == TrayNotice::copied && now >= notice_until_) {
    notice_ = TrayNotice::none;
  }
  if (notice_ == TrayNotice::erased && !held_) {
    notice_ = TrayNotice::none;
  }
  TrayView out;
  out.notice = notice_;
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
  if (held_) {
    drop_held();
    prune(now_);
  }
  const Clip* clip = find(id);
  if (clip == nullptr) {
    return CopyResult::missing;
  }
  deps_.pasteboard->replace(clip->text);
  copy_flash_ = true;
  return CopyResult::replaced;
}

TrayView Engine::erase(ClipId id, Instant now) {
  Depth depth(depth_);
  advance(now);
  if (held_) {
    drop_held();
  }
  auto& clips = state_.tray.clips;
  const auto found = std::find_if(clips.begin(), clips.end(),
                                  [id](const Clip& clip) { return clip.id == id; });
  if (found == clips.end()) {
    return view(now);
  }
  const auto index = static_cast<std::size_t>(found - clips.begin());
  held_ = HeldErase{*found, index, now + limits_.undo()};
  clips.erase(found);
  copy_flash_ = false;
  notice_ = TrayNotice::erased;
  notice_until_ = held_->until;
  return view(now);
}

TrayView Engine::undo(Instant now) {
  Depth depth(depth_);
  advance(now);
  if (held_) {
    auto& clips = state_.tray.clips;
    const auto index = std::min(held_->index, clips.size());
    clips.insert(clips.begin() + static_cast<std::ptrdiff_t>(index), held_->clip);
    held_.reset();
    notice_ = TrayNotice::none;
  }
  return view(now);
}

TrayView Engine::commit_erase(Instant now) {
  Depth depth(depth_);
  advance(now);
  drop_held();
  notice_ = TrayNotice::none;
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
  } else if (started == FetchStart::already) {
    settle_ready();
  } else {
    auto progress = deps_.models->progress();
    if (progress.kind == ModelProgressKind::failed) {
      gate_ = GateFetchFailed{};
    } else if (progress.kind == ModelProgressKind::ready) {
      settle_ready();
    } else {
      gate_ = GateFetching{progress.fraction, progress.minutes};
    }
  }
  return picture(false, AccentQuiet{});
}

FirstScreen Engine::first_screen() {
  Depth depth(depth_);
  advance(now_);
  auto missing = blockers(Source::from_key(state_.shortcut));
  const bool model = missing.count(Blocker::model) != 0;
  const bool permission = missing.count(Blocker::microphone) != 0 || missing.count(Blocker::accessibility) != 0;
  auto paint = [&] {
    if (draw_) {
      draw_(picture(false, AccentQuiet{}));
    }
  };
  if (model) {
    hold_permissions_ = false;
    gate_ = GateBlocked{{Blocker::model}};
    paint();
    return FirstScreen::model;
  }
  if (permission) {
    missing.erase(Blocker::model);
    hold_permissions_ = true;
    gate_ = GateBlocked{std::move(missing)};
    paint();
    return FirstScreen::permissions;
  }
  hold_permissions_ = false;
  return FirstScreen::none;
}

Picture Engine::begin() {
  Depth depth(depth_);
  advance(now_);
  if (std::holds_alternative<GateReady>(gate_)) {
    auto missing = blockers(Source::from_key(state_.shortcut));
    missing.erase(Blocker::model);
    if (!missing.empty()) {
      hold_permissions_ = true;
      gate_ = GateBlocked{std::move(missing)};
    } else {
      hold_permissions_ = false;
      gate_ = GateClear{};
    }
  } else if (hold_permissions_) {
    auto missing = blockers(Source::from_key(state_.shortcut));
    missing.erase(Blocker::model);
    if (missing.empty()) {
      hold_permissions_ = false;
      gate_ = GateClear{};
    }
  }
  auto pic = picture(false, AccentQuiet{});
  if (draw_) {
    draw_(pic);
  }
  return pic;
}

Picture Engine::recheck() {
  Depth depth(depth_);
  advance(now_);
  refresh_gate();
  auto pic = picture(false, AccentQuiet{});
  if (draw_) {
    draw_(pic);
  }
  return pic;
}

void Engine::refresh_gate() {
  if (!hold_permissions_) {
    return;
  }
  auto missing = blockers(Source::from_key(state_.shortcut));
  missing.erase(Blocker::model);
  gate_ = GateBlocked{std::move(missing)};
}

Picture Engine::picture(bool chime, Accent accent) const {
  Picture out;
  out.chime = chime;
  out.accent = accent;
  out.gate = gate_;
  out.listen = listen_keys();
  auto clips = state_.tray.clips;
  std::sort(clips.begin(), clips.end(), newer);
  out.tray_count = clips.size();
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
    audio = Audio{};
    state_.phase = PhaseIdle{NoticeDiscarded{DiscardWhy::empty_audio}};
    return;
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
  if (transcript.kind == TranscriptKind::nothing) {
    state_.phase = PhaseIdle{NoticeDiscarded{DiscardWhy::empty_audio}};
  } else {
    state_.phase = PhaseIdle{NoticeDiscarded{DiscardWhy::model_failed}};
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
      deps_.field->finish_insertion(false);
      return CommitEnd::held;
    }
    deps_.field->prepare_insertion(field.token, text);
    const auto borrowed = deps_.pasteboard->borrow(text);
    const bool entered = borrowed == BorrowOutcome::restored || borrowed == BorrowOutcome::person_copied;
    deps_.field->finish_insertion(entered);
    return entered ? CommitEnd::delivered : CommitEnd::held;
  }
  if (deps_.field->write_and_read_back(field.token, text) == WriteOutcome::confirmed) {
    return CommitEnd::delivered;
  }
  deps_.field->finish_insertion(false);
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

void Engine::release_held(Instant now) {
  if (!held_) {
    return;
  }
  const bool expired = age(now, held_->clip.born) >= limits_.prazo();
  const bool due = now >= held_->until;
  if (!expired && !due) {
    return;
  }
  held_.reset();
  if (notice_ == TrayNotice::erased) {
    notice_ = TrayNotice::none;
  }
}

void Engine::drop_held() {
  if (!held_) {
    return;
  }
  held_.reset();
  if (notice_ == TrayNotice::erased) {
    notice_ = TrayNotice::none;
  }
}

void Engine::prune(Instant now) {
  release_held(now);
  auto& clips = state_.tray.clips;
  clips.erase(std::remove_if(clips.begin(), clips.end(),
                             [&](const Clip& clip) { return age(now, clip.born) >= limits_.prazo(); }),
              clips.end());
  std::sort(clips.begin(), clips.end(), newer);
  while (clips.size() > limits_.teto()) {
    clips.pop_back();
  }
  auto stored = clips;
  if (held_) {
    const auto index = std::min(held_->index, stored.size());
    stored.insert(stored.begin() + static_cast<std::ptrdiff_t>(index), held_->clip);
  }
  deps_.clips->replace_all(stored);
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
