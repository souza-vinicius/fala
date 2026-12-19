#include "fala/limits.hpp"
#include "fala/root.hpp"
#include "ports/disk.hpp"
#include "surfaces/gate.hpp"
#include "surfaces/notch.hpp"
#include "surfaces/shortcut.hpp"
#include "surfaces/window.hpp"

#include <chrono>
#include <filesystem>
#include <functional>
#include <iostream>
#include <stdexcept>
#include <string>
#include <utility>

namespace {

int g_fails = 0;

void check(bool ok, const char* text) {
  if (!ok) {
    std::cerr << "FAIL " << text << "\n";
    ++g_fails;
  }
}

#define CHECK(...) check(static_cast<bool>(__VA_ARGS__), #__VA_ARGS__)

const char* kMarker = "AUDIO-MARKER";
const fala::Key kShortcut{1};
const fala::Key kOther{2};

bool has_marker(const std::string& text) { return text.find(kMarker) != std::string::npos; }

std::string bytes_of(const fala::Audio& audio) {
  return std::string(audio.bytes.begin(), audio.bytes.end());
}

bool notice_is(const fala::Picture& picture, auto&& probe) {
  const auto* idle = std::get_if<fala::CardIdle>(&picture.card);
  return idle != nullptr && probe(idle->notice);
}

class FakeSpeech : public fala::Speech {
 public:
  fala::Audio last;
  int calls = 0;
  int abandons = 0;
  bool hold = false;
  fala::TranscriptKind kind = fala::TranscriptKind::words;
  std::string text = "texto da tomada";
  std::function<void(fala::TakeId, fala::Transcript)> pending;
  fala::Cancel pending_cancel{};

  void transcribe(fala::Audio audio, fala::Cancel cancel,
                  std::function<void(fala::TakeId, fala::Transcript)> done) override {
    ++calls;
    last = std::move(audio);
    pending = std::move(done);
    pending_cancel = cancel;
    if (!hold) {
      finish();
    }
  }

  void finish() {
    fala::Transcript transcript;
    transcript.kind = kind;
    if (kind == fala::TranscriptKind::words) {
      transcript.words = plain(text);
    }
    pending(pending_cancel.value, std::move(transcript));
  }

  void abandon(fala::Cancel) override { ++abandons; }

  int preloads = 0;
  void preload() override { ++preloads; }

  fala::PlainText make(std::string value) {
    auto text_out = plain(std::move(value));
    if (!text_out) {
      throw std::runtime_error("plain recusou");
    }
    return *text_out;
  }
};

class FakeMic : public fala::Mic {
 public:
  int starts = 0;
  int stops = 0;
  bool quiet = false;

  void start() override { ++starts; }

  fala::Audio stop() override {
    ++stops;
    fala::Audio audio;
    if (!quiet) {
      audio.bytes.assign(kMarker, kMarker + std::char_traits<char>::length(kMarker));
    }
    return audio;
  }

  bool silent(const fala::Audio& audio) override { return quiet || audio.bytes.empty(); }
};

class FakeField : public fala::Field {
 public:
  enum class Mode { field, none, password };
  Mode mode = Mode::field;
  fala::ReadBack read_back = fala::ReadBack::possible;
  fala::Still still_result = fala::Still::here;
  fala::WriteOutcome write_result = fala::WriteOutcome::confirmed;
  int captures = 0;
  int writes = 0;
  int stills = 0;
  int prepares = 0;
  int finishes = 0;
  bool last_entered = false;
  bool fail_write = false;
  std::optional<fala::FieldRect> bounds;

  fala::Capture capture() override {
    ++captures;
    if (mode == Mode::password) {
      return fala::CapturePassword{};
    }
    if (mode == Mode::none) {
      return fala::Aim{fala::AimNone{}};
    }
    return fala::Aim{fala::AimField{fala::FieldToken{7}, read_back}};
  }

  fala::Still still(fala::FieldToken) override {
    ++stills;
    return still_result;
  }

  fala::WriteOutcome write_and_read_back(fala::FieldToken, const fala::PlainText&) override {
    ++writes;
    bounds.reset();
    if (fail_write) {
      throw std::runtime_error("escrita");
    }
    if (write_result == fala::WriteOutcome::confirmed) {
      bounds = fala::FieldRect{1, 2, 80, 18};
    }
    return write_result;
  }

  void prepare_insertion(fala::FieldToken, const fala::PlainText&) override {
    ++prepares;
    bounds.reset();
  }

  void finish_insertion(bool entered) override {
    ++finishes;
    last_entered = entered;
    if (entered) {
      bounds = fala::FieldRect{4, 5, 90, 16};
    } else {
      bounds.reset();
    }
  }

  std::optional<fala::FieldRect> inserted_bounds() const override { return bounds; }
};

class FakePasteboard : public fala::Pasteboard {
 public:
  int borrows = 0;
  int replaces = 0;
  fala::BorrowOutcome borrow_result = fala::BorrowOutcome::restored;

  fala::BorrowOutcome borrow(const fala::PlainText&) override {
    ++borrows;
    return borrow_result;
  }

  void replace(const fala::PlainText&) override { ++replaces; }
};

class FakeModels : public fala::Models {
 public:
  bool is_ready = true;
  fala::FetchStart fetch_result = fala::FetchStart::started;
  fala::ModelProgress prog{fala::ModelProgressKind::ready, 1};
  int fetches = 0;
  std::function<void()> changed;

  bool ready() override { return is_ready; }
  fala::FetchStart fetch() override {
    ++fetches;
    return fetch_result;
  }
  fala::ModelProgress progress() override { return prog; }
  void watch(std::function<void()> next) override { changed = std::move(next); }

  void notify() {
    if (changed) {
      changed();
    }
  }
};

class FakePermissions : public fala::Permissions {
 public:
  std::set<fala::Blocker> blockers;
  std::set<fala::Blocker> missing(fala::Source, fala::Key) override { return blockers; }
};

class FakeClipStore : public fala::ClipStore {
 public:
  std::vector<fala::Clip> saved;
  std::vector<fala::Clip> load() override { return saved; }
  void replace_all(const std::vector<fala::Clip>& clips) override { saved = clips; }
};

class FakeClock : public fala::Clock {
 public:
  int armed = 0;
  std::function<void(fala::Instant)> fire;
  void every(fala::Duration, std::function<void(fala::Instant)> callback) override {
    ++armed;
    fire = std::move(callback);
  }
};

struct Harness {
  FakeMic mic;
  FakeField field;
  FakePasteboard pasteboard;
  FakeSpeech speech;
  FakeModels models;
  FakePermissions permissions;
  FakeClipStore clips;
  FakeClock clock;
  int paints = 0;
  fala::Picture painted{};
  fala::Surfaces surfaces;

  explicit Harness(std::function<void(Harness&)> prepare = {}, fala::ClipStore* store = nullptr) {
    if (prepare) {
      prepare(*this);
    }
    fala::Deps deps;
    deps.mic = &mic;
    deps.field = &field;
    deps.pasteboard = &pasteboard;
    deps.speech = &speech;
    deps.models = &models;
    deps.permissions = &permissions;
    deps.clips = store != nullptr ? store : &clips;
    deps.clock = &clock;
    deps.default_shortcut = kShortcut;
    surfaces = fala::open(deps, [this](const fala::Picture& picture) {
      ++paints;
      painted = picture;
    });
  }

  Harness(const Harness&) = delete;
  Harness& operator=(const Harness&) = delete;

  fala::Top& top() { return surfaces.top(); }
  fala::TrayWindow& window() { return surfaces.window(); }
  fala::Gate& gate() { return surfaces.gate(); }
};

const fala::Instant kT0{std::chrono::seconds(1'700'000'000)};

fala::Picture toque(Harness& harness, fala::Instant t0) {
  auto started = fala::notch_edge(harness.top(), fala::Edge::down, t0);
  CHECK(started.chime);
  CHECK(std::holds_alternative<fala::CardListening>(started.card));
  CHECK(std::holds_alternative<fala::RemainingHidden>(
      std::get<fala::CardListening>(started.card).remaining));
  fala::notch_edge(harness.top(), fala::Edge::up, t0 + std::chrono::milliseconds(1));
  return fala::notch_edge(harness.top(), fala::Edge::down, t0 + std::chrono::milliseconds(2));
}

void check_limits() {
  const fala::Limits limits;
  CHECK(limits.prazo() > limits.ceiling());
  CHECK(limits.ceiling() > limits.show_remaining());
  CHECK(limits.teto() > limits.card());
  CHECK(limits.card() > 0);
  CHECK(limits.undo() == std::chrono::seconds(5));
  CHECK(limits.copied() == std::chrono::milliseconds(2600));
}

void check_undo() {
  const fala::Limits limits;
  Harness harness([&](Harness& self) {
    self.clips.saved.push_back(fala::Clip{1, self.speech.make("antigo"), kT0});
    self.clips.saved.push_back(fala::Clip{2, self.speech.make("novo"), kT0 + std::chrono::minutes(1)});
  });
  const auto opened = fala::window_view(harness.window(), kT0 + std::chrono::minutes(2));
  CHECK(opened.rows.size() == 2);
  CHECK(opened.rows[0].clip.id == 2);
  auto gone = fala::window_delete(harness.window(), 1, kT0 + std::chrono::minutes(2));
  CHECK(gone.rows.size() == 1);
  CHECK(gone.rows[0].clip.id == 2);
  CHECK(harness.clips.saved.size() == 2);
  auto back = fala::window_undo(harness.window(), kT0 + std::chrono::minutes(2) + std::chrono::seconds(1));
  CHECK(back.rows.size() == 2);
  CHECK(back.rows[0].clip.id == 2);
  CHECK(back.rows[1].clip.id == 1);
  CHECK(harness.clips.saved.size() == 2);

  Harness closed([&](Harness& self) {
    self.clips.saved.push_back(fala::Clip{7, self.speech.make("fica"), kT0});
  });
  fala::window_delete(closed.window(), 7, kT0);
  CHECK(closed.clips.saved.size() == 1);
  auto shut = fala::window_commit_delete(closed.window(), kT0 + std::chrono::seconds(1));
  CHECK(shut.rows.empty());
  CHECK(closed.clips.saved.empty());

  Harness expired([&](Harness& self) {
    self.clips.saved.push_back(fala::Clip{8, self.speech.make("prazo"), kT0});
  });
  fala::window_delete(expired.window(), 8, kT0 + std::chrono::seconds(1));
  CHECK(expired.clips.saved.size() == 1);
  const auto later = kT0 + limits.prazo() + std::chrono::hours(1);
  auto dropped = fala::window_view(expired.window(), later);
  CHECK(dropped.rows.empty());
  CHECK(dropped.notice == fala::TrayNotice::none);
  CHECK(expired.clips.saved.empty());
  auto refused = fala::window_undo(expired.window(), later + std::chrono::seconds(1));
  CHECK(refused.rows.empty());
  CHECK(expired.clips.saved.empty());

  Harness timed([&](Harness& self) {
    self.clips.saved.push_back(fala::Clip{9, self.speech.make("aviso"), kT0});
  });
  const auto started = kT0 + std::chrono::seconds(2);
  fala::window_delete(timed.window(), 9, started);
  CHECK(timed.clips.saved.size() == 1);
  auto ended = fala::window_view(timed.window(), started + limits.undo());
  CHECK(ended.rows.empty());
  CHECK(ended.notice == fala::TrayNotice::none);
  CHECK(timed.clips.saved.empty());
}

void check_audio_absent(const Harness& harness, const fala::TrayView& tray) {
  for (const auto& row : tray.rows) {
    CHECK(!has_marker(row.clip.text.value()));
  }
  for (const auto& clip : harness.clips.saved) {
    CHECK(!has_marker(clip.text.value()));
  }
}

void check_delivered() {
  Harness harness;
  auto done = toque(harness, kT0);
  CHECK(notice_is(done, [](const fala::Notice& notice) {
    return std::holds_alternative<fala::NoticeDelivered>(notice);
  }));
  CHECK(harness.field.writes == 1);
  CHECK(harness.field.stills == 0);
  CHECK(harness.pasteboard.borrows == 0);
  CHECK(harness.pasteboard.replaces == 0);
  CHECK(harness.speech.calls == 1);
  CHECK(bytes_of(harness.speech.last) == kMarker);
  CHECK(harness.paints == 0);
  auto tray = fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(3));
  CHECK(tray.rows.size() == 1);
  CHECK(done.front.size() == 1);
  CHECK(!has_marker(done.front[0].text.value()));
  check_audio_absent(harness, tray);
  CHECK(std::string(fala::paint_notch(done).line) == "Entregue");
  CHECK(std::string(fala::paint_notch(done).line).find("Colar") == std::string::npos);
  CHECK(std::string(fala::paint_notch(done).line).find("iCloud") == std::string::npos);
  CHECK(std::string(fala::paint_notch(done).line).find("ditado") == std::string::npos);
}

// Reabrir o app traz recortes da bandeja com ids antigos. A numeração da tomada nova continua
// depois deles. Antes, o id 1 da tomada nova batia com o recorte guardado e o recorte novo se perdia.
void check_reopened() {
  const std::string old_text = "Recorte de antes de reabrir.";
  Harness harness([&](Harness& h) {
    h.clips.saved.push_back(fala::Clip{1, *fala::accept_plain(old_text), kT0 - std::chrono::hours(1)});
    h.clips.saved.push_back(fala::Clip{2, *fala::accept_plain(old_text + " Outro."), kT0 - std::chrono::minutes(30)});
  });
  auto done = toque(harness, kT0);
  const auto* idle = std::get_if<fala::CardIdle>(&done.card);
  CHECK(idle != nullptr);
  const auto* delivered = idle == nullptr ? nullptr : std::get_if<fala::NoticeDelivered>(&idle->notice);
  CHECK(delivered != nullptr);
  CHECK(delivered == nullptr || delivered->clip > 2);
  CHECK(harness.clips.saved.size() == 3);
  CHECK(!done.front.empty());
  CHECK(done.front.empty() || done.front[0].text.value().find("antes de reabrir") == std::string::npos);
  CHECK(done.front.empty() || delivered == nullptr || done.front[0].id == delivered->clip);
}

void check_highlight() {
  CHECK(std::abs(fala::insertion_flash_alpha(0) - 0.22) < 0.0001);
  CHECK(std::abs(fala::insertion_flash_alpha(0.55 * 1.9) - 0.12) < 0.0001);
  CHECK(fala::insertion_flash_alpha(1.9) == 0);
  CHECK(fala::insertion_flash_alpha(2) == 0);
  const double early = fala::insertion_flash_alpha(0.55 * 1.9 * 0.5);
  CHECK(early < 0.17);
  CHECK(early > 0.12);
  {
    Harness harness;
    auto done = toque(harness, kT0);
    CHECK(std::holds_alternative<fala::NoticeDelivered>(std::get<fala::CardIdle>(done.card).notice));
    CHECK(harness.field.prepares == 0);
    CHECK(harness.field.finishes == 0);
    const auto bounds = harness.field.inserted_bounds();
    CHECK(bounds.has_value());
    CHECK(bounds->width == 80);
  }
  {
    Harness harness;
    harness.field.read_back = fala::ReadBack::impossible;
    harness.pasteboard.borrow_result = fala::BorrowOutcome::restored;
    auto done = toque(harness, kT0);
    CHECK(std::holds_alternative<fala::NoticeDelivered>(std::get<fala::CardIdle>(done.card).notice));
    CHECK(harness.field.prepares == 1);
    CHECK(harness.field.finishes == 1);
    CHECK(harness.field.last_entered);
    const auto bounds = harness.field.inserted_bounds();
    CHECK(bounds.has_value());
    CHECK(bounds->x == 4);
  }
  {
    Harness harness;
    harness.field.read_back = fala::ReadBack::impossible;
    harness.pasteboard.borrow_result = fala::BorrowOutcome::unrestorable;
    auto done = toque(harness, kT0);
    CHECK(std::holds_alternative<fala::NoticeHeld>(std::get<fala::CardIdle>(done.card).notice));
    CHECK(harness.field.prepares == 1);
    CHECK(harness.field.finishes == 1);
    CHECK(!harness.field.last_entered);
    CHECK(!harness.field.inserted_bounds().has_value());
  }
  {
    Harness harness;
    harness.field.write_result = fala::WriteOutcome::failed;
    auto done = toque(harness, kT0);
    CHECK(std::holds_alternative<fala::NoticeHeld>(std::get<fala::CardIdle>(done.card).notice));
    CHECK(harness.field.finishes == 1);
    CHECK(!harness.field.inserted_bounds().has_value());
  }
}

void check_held() {
  Harness harness;
  harness.field.mode = FakeField::Mode::none;
  auto done = toque(harness, kT0);
  CHECK(notice_is(done, [](const fala::Notice& notice) {
    return std::holds_alternative<fala::NoticeHeld>(notice);
  }));
  CHECK(harness.field.writes == 0);
  CHECK(harness.pasteboard.borrows == 0);
  CHECK(harness.pasteboard.replaces == 0);
  CHECK(bytes_of(harness.speech.last) == kMarker);
  auto tray = fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(3));
  CHECK(tray.rows.size() == 1);
  check_audio_absent(harness, tray);
  CHECK(std::string(fala::paint_notch(done).line) == "Guardada");
  CHECK(fala::paint_notch(done).sub == "O texto ficou na bandeja.");
}

void check_discarded() {
  Harness harness;
  fala::notch_edge(harness.top(), fala::Edge::down, kT0);
  auto done = fala::notch_cancel(harness.top(), kT0 + std::chrono::milliseconds(1));
  CHECK(notice_is(done, [](const fala::Notice& notice) {
    const auto* discarded = std::get_if<fala::NoticeDiscarded>(&notice);
    return discarded != nullptr && discarded->why == fala::DiscardWhy::cancelled;
  }));
  CHECK(harness.speech.calls == 0);
  CHECK(harness.mic.stops == 1);
  CHECK(harness.field.writes == 0);
  CHECK(harness.pasteboard.borrows == 0);
  auto tray = fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(2));
  CHECK(tray.rows.empty());
  check_audio_absent(harness, tray);
  CHECK(std::string(fala::paint_notch(done).line) == "Descartada");
  CHECK(fala::paint_notch(done).phrase == "Nada entrou no campo ativo.");
}

// Subir recolhe o cartão sem mexer na tomada. Ele fica recolhido até uma tomada nova
// começar ou até não sobrar cartão para trazer de volta.
void check_fold() {
  fala::Picture vazio;
  fala::Picture ouvindo;
  ouvindo.card = fala::CardListening{};
  fala::Picture escrevendo;
  escrevendo.card = fala::CardWriting{};
  fala::Picture entregue;
  entregue.card = fala::CardIdle{fala::NoticeDelivered{1}};
  fala::Picture guardada;
  guardada.card = fala::CardIdle{fala::NoticeHeld{1}};
  CHECK(!fala::can_fold(vazio));
  CHECK(fala::can_fold(ouvindo));
  CHECK(fala::can_fold(escrevendo));
  CHECK(fala::can_fold(entregue));
  // A mesma tomada segue recolhida de Ouvindo a Entregue.
  CHECK(fala::fold_holds(ouvindo, ouvindo));
  CHECK(fala::fold_holds(ouvindo, escrevendo));
  CHECK(fala::fold_holds(escrevendo, entregue));
  CHECK(fala::fold_holds(entregue, guardada));
  // Uma tomada nova desce sozinha.
  CHECK(!fala::fold_holds(entregue, ouvindo));
  CHECK(!fala::fold_holds(vazio, ouvindo));
  // Sem cartão para trazer de volta, nada fica recolhido.
  CHECK(!fala::fold_holds(entregue, vazio));
}

void check_chord() {
  using std::chrono::milliseconds;
  const auto quiet = [](const fala::Picture& picture) {
    const auto* idle = std::get_if<fala::CardIdle>(&picture.card);
    return idle != nullptr && std::holds_alternative<fala::NoticeNone>(idle->notice);
  };
  {
    // Option direita mais seta: a tomada some sem aviso, e a seta segue para o campo.
    Harness harness;
    auto started = fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::down, kT0);
    CHECK(std::holds_alternative<fala::CardListening>(started.card));
    auto chord = fala::shortcut_chord(harness.top(), kT0 + milliseconds(60));
    CHECK(!chord.consumed);
    CHECK(quiet(chord));
    CHECK(!chord.chime);
    CHECK(harness.mic.stops == 1);
    CHECK(harness.speech.calls == 0);
    CHECK(harness.field.writes == 0);
    CHECK(harness.pasteboard.borrows == 0);
    auto released = fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::up, kT0 + milliseconds(90));
    CHECK(quiet(released));
    CHECK(harness.mic.starts == 1);
    auto tray = fala::window_view(harness.window(), kT0 + milliseconds(100));
    CHECK(tray.rows.empty());
    check_audio_absent(harness, tray);
  }
  {
    // A segura longa também é acorde enquanto a tecla está apertada.
    Harness harness;
    fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::down, kT0);
    auto chord = fala::shortcut_chord(harness.top(), kT0 + std::chrono::seconds(2));
    CHECK(quiet(chord));
    CHECK(harness.speech.calls == 0);
  }
  {
    // No toque a tecla já subiu. Digitar durante Ouvindo não encerra a tomada.
    Harness harness;
    fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::down, kT0);
    fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::up, kT0 + milliseconds(100));
    auto typed = fala::shortcut_chord(harness.top(), kT0 + milliseconds(500));
    CHECK(!typed.consumed);
    CHECK(std::holds_alternative<fala::CardListening>(typed.card));
    CHECK(harness.mic.stops == 0);
  }
  {
    // A tomada do notch não tem tecla apertada.
    Harness harness;
    fala::notch_edge(harness.top(), fala::Edge::down, kT0);
    auto typed = fala::shortcut_chord(harness.top(), kT0 + milliseconds(50));
    CHECK(std::holds_alternative<fala::CardListening>(typed.card));
    CHECK(harness.mic.stops == 0);
  }
  {
    // Em repouso e em Escrevendo, a tecla passa e nada muda.
    Harness harness;
    auto idle = fala::shortcut_chord(harness.top(), kT0);
    CHECK(!idle.consumed);
    CHECK(quiet(idle));
    harness.speech.hold = true;
    auto writing = toque(harness, kT0 + milliseconds(10));
    CHECK(std::holds_alternative<fala::CardWriting>(writing.card));
    auto typed = fala::shortcut_chord(harness.top(), kT0 + milliseconds(20));
    CHECK(!typed.consumed);
    CHECK(std::holds_alternative<fala::CardWriting>(typed.card));
    CHECK(harness.speech.abandons == 0);
  }
}

void check_closed_paths(const fala::Limits& limits) {
  {
    Harness harness;
    harness.field.read_back = fala::ReadBack::impossible;
    harness.field.still_result = fala::Still::moved;
    auto done = toque(harness, kT0);
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      return std::holds_alternative<fala::NoticeHeld>(notice);
    }));
    CHECK(harness.field.stills == 1);
    CHECK(harness.pasteboard.borrows == 0);
    CHECK(harness.field.writes == 0);
  }
  {
    Harness harness;
    harness.field.read_back = fala::ReadBack::impossible;
    harness.pasteboard.borrow_result = fala::BorrowOutcome::restored;
    auto done = toque(harness, kT0);
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      return std::holds_alternative<fala::NoticeDelivered>(notice);
    }));
    CHECK(harness.pasteboard.borrows == 1);
    CHECK(harness.field.writes == 0);
    CHECK(harness.pasteboard.replaces == 0);
  }
  {
    Harness harness;
    harness.field.write_result = fala::WriteOutcome::failed;
    auto done = toque(harness, kT0);
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      return std::holds_alternative<fala::NoticeHeld>(notice);
    }));
    CHECK(harness.pasteboard.borrows == 0);
    auto tray = fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(3));
    CHECK(tray.rows.size() == 1);
  }
  {
    Harness harness;
    harness.field.mode = FakeField::Mode::password;
    auto done = fala::notch_edge(harness.top(), fala::Edge::down, kT0);
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      return std::holds_alternative<fala::NoticePassword>(notice);
    }));
    CHECK(harness.mic.starts == 0);
    CHECK(fala::window_view(harness.window(), kT0).rows.empty());
    CHECK(std::string(fala::paint_notch(done).line) == "Campo de senha");
    CHECK(fala::paint_notch(done).phrase == "O Fala! não abre tomada em campos de senha.");
  }
  {
    Harness harness;
    toque(harness, kT0);
    auto tray = fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(3));
    const auto id = tray.rows[0].clip.id;
    const auto writes = harness.field.writes;
    const auto borrows = harness.pasteboard.borrows;
    const auto replaces = harness.pasteboard.replaces;
    harness.field.mode = FakeField::Mode::password;
    auto blocked = fala::notch_cola(harness.top(), id, kT0 + std::chrono::seconds(4));
    CHECK(notice_is(blocked, [](const fala::Notice& notice) {
      return std::holds_alternative<fala::NoticePassword>(notice);
    }));
    CHECK(std::string(fala::paint_notch(blocked).line) == "Campo de senha");
    CHECK(harness.field.writes == writes);
    CHECK(harness.pasteboard.borrows == borrows);
    CHECK(harness.pasteboard.replaces == replaces);
    tray = fala::window_view(harness.window(), kT0 + std::chrono::seconds(4));
    CHECK(tray.rows.size() == 1);
    CHECK(tray.rows[0].clip.id == id);
  }
  {
    Harness harness;
    auto done = toque(harness, kT0);
    auto tray = fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(3));
    const auto born = tray.rows[0].clip.born;
    const auto id = tray.rows[0].clip.id;
    auto again = fala::notch_cola(harness.top(), id, kT0 + std::chrono::seconds(5));
    tray = fala::window_view(harness.window(), kT0 + std::chrono::seconds(5));
    CHECK(tray.rows.size() == 1);
    CHECK(tray.rows[0].clip.born == born);
    CHECK(std::holds_alternative<fala::AccentPhrase>(again.accent));
    (void)done;
  }
  {
    Harness harness;
    toque(harness, kT0);
    auto tray = fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(3));
    const auto id = tray.rows[0].clip.id;
    const auto born = tray.rows[0].clip.born;
    harness.field.mode = FakeField::Mode::none;
    const auto writes = harness.field.writes;
    auto missed = fala::notch_cola(harness.top(), id, kT0 + std::chrono::seconds(4));
    CHECK(std::string(fala::paint_notch(missed).line) == "Guardada");
    CHECK(std::string(fala::paint_notch(missed).control) == "cola");
    CHECK(notice_is(missed, [](const fala::Notice& notice) {
      return std::holds_alternative<fala::NoticeColaDidNotEnter>(notice);
    }));
    CHECK(harness.pasteboard.borrows == 0);
    CHECK(harness.field.writes == writes);
    tray = fala::window_view(harness.window(), kT0 + std::chrono::seconds(4));
    CHECK(tray.rows[0].clip.born == born);
  }
  {
    Harness harness;
    harness.speech.hold = true;
    auto writing = toque(harness, kT0);
    CHECK(std::holds_alternative<fala::CardWriting>(writing.card));
    CHECK(harness.paints == 0);
    const auto starts = harness.mic.starts;
    auto again = fala::notch_edge(harness.top(), fala::Edge::down, kT0 + std::chrono::milliseconds(4));
    CHECK(std::holds_alternative<fala::CardWriting>(again.card));
    CHECK(harness.mic.starts == starts);
    const auto captures = harness.field.captures;
    auto during = fala::notch_cola(harness.top(), 1, kT0 + std::chrono::milliseconds(5));
    CHECK(std::holds_alternative<fala::CardWriting>(during.card));
    CHECK(harness.field.captures == captures);
  }
  {
    Harness harness;
    toque(harness, kT0);
    auto tray = fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(3));
    const auto id = tray.rows[0].clip.id;
    harness.speech.hold = true;
    auto writing = toque(harness, kT0 + std::chrono::seconds(1));
    CHECK(std::holds_alternative<fala::CardWriting>(writing.card));
    CHECK(fala::window_copy(harness.window(), id) == fala::CopyResult::replaced);
    CHECK(harness.pasteboard.replaces == 1);
    CHECK(harness.pasteboard.borrows == 0);
  }
  {
    Harness harness;
    harness.speech.hold = true;
    toque(harness, kT0);
    auto done = fala::notch_cancel(harness.top(), kT0 + std::chrono::milliseconds(4));
    CHECK(harness.speech.abandons == 1);
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      const auto* discarded = std::get_if<fala::NoticeDiscarded>(&notice);
      return discarded != nullptr && discarded->why == fala::DiscardWhy::cancelled;
    }));
    harness.speech.finish();
    CHECK(fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(5)).rows.empty());
    CHECK(harness.paints == 0);
  }
  {
    Harness harness;
    fala::notch_edge(harness.top(), fala::Edge::down, kT0);
    fala::window_view(harness.window(), kT0 + limits.ceiling());
    auto done = fala::notch_edge(harness.top(), fala::Edge::up, kT0 + limits.ceiling());
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      return std::holds_alternative<fala::NoticeDelivered>(notice);
    }));
    CHECK(harness.speech.calls == 1);
    CHECK(!fala::window_view(harness.window(), kT0 + limits.ceiling()).rows.empty());
  }
  {
    Harness harness;
    auto started = fala::notch_edge(harness.top(), fala::Edge::down, kT0);
    CHECK(std::holds_alternative<fala::RemainingHidden>(
        std::get<fala::CardListening>(started.card).remaining));
    auto later = fala::notch_edge(harness.top(), fala::Edge::up, kT0 + limits.show_remaining());
    CHECK(std::holds_alternative<fala::RemainingLeft>(
        std::get<fala::CardListening>(later.card).remaining));
    const auto left = std::get<fala::RemainingLeft>(std::get<fala::CardListening>(later.card).remaining).left;
    const auto seconds = std::chrono::duration_cast<std::chrono::seconds>(left).count();
    const auto painted = fala::paint_notch(later);
    CHECK(std::string(painted.line) == "Ouvindo");
    CHECK(painted.meta == "faltam " + std::to_string(seconds) + " s");
    CHECK(harness.mic.stops == 0);
  }
  {
    Harness harness;
    auto started = fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::down, kT0);
    CHECK(std::holds_alternative<fala::CardListening>(started.card));
    auto still =
        fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::up, kT0 + std::chrono::milliseconds(299));
    CHECK(std::holds_alternative<fala::CardListening>(still.card));
    CHECK(harness.mic.stops == 0);
    auto done =
        fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::down, kT0 + std::chrono::milliseconds(300));
    CHECK(!std::holds_alternative<fala::CardListening>(done.card));
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      return std::holds_alternative<fala::NoticeDelivered>(notice) ||
             std::holds_alternative<fala::NoticeHeld>(notice) ||
             std::holds_alternative<fala::NoticeDiscarded>(notice);
    }));
    CHECK(harness.speech.calls == 1);
  }
  {
    Harness harness;
    fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::down, kT0);
    auto done =
        fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::up, kT0 + std::chrono::milliseconds(300));
    CHECK(!std::holds_alternative<fala::CardListening>(done.card));
    CHECK(harness.speech.calls == 1);
    CHECK(harness.mic.stops == 1);
  }
  {
    Harness harness;
    auto started = fala::notch_edge(harness.top(), fala::Edge::down, kT0);
    CHECK(std::holds_alternative<fala::CardListening>(started.card));
    auto done =
        fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::down, kT0 + std::chrono::milliseconds(1));
    CHECK(!std::holds_alternative<fala::CardListening>(done.card));
    CHECK(harness.mic.stops == 1);
  }
  {
    Harness harness;
    auto started = fala::shortcut_edge(harness.top(), kShortcut, fala::Edge::down, kT0);
    CHECK(std::holds_alternative<fala::CardListening>(started.card));
    auto done = fala::notch_edge(harness.top(), fala::Edge::down, kT0 + std::chrono::milliseconds(1));
    CHECK(!std::holds_alternative<fala::CardListening>(done.card));
    CHECK(harness.mic.stops == 1);
  }
  {
    Harness harness;
    auto ignored = fala::shortcut_edge(harness.top(), kOther, fala::Edge::down, kT0);
    CHECK(!ignored.consumed);
    CHECK(harness.mic.starts == 0);
  }
  {
    Harness harness;
    harness.mic.quiet = true;
    auto done = toque(harness, kT0);
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      const auto* discarded = std::get_if<fala::NoticeDiscarded>(&notice);
      return discarded != nullptr && discarded->why == fala::DiscardWhy::empty_audio;
    }));
    CHECK(harness.speech.calls == 0);
    CHECK(fala::window_view(harness.window(), kT0).rows.empty());
    CHECK(std::string(fala::paint_notch(done).line) == "Descartada");
    CHECK(fala::paint_notch(done).phrase == "O áudio veio vazio.");
    CHECK(fala::paint_notch(done).sub == "Nada entrou no campo ativo.");
    CHECK(harness.mic.stops == 1);
  }
  {
    Harness harness;
    harness.speech.kind = fala::TranscriptKind::nothing;
    auto done = toque(harness, kT0);
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      const auto* discarded = std::get_if<fala::NoticeDiscarded>(&notice);
      return discarded != nullptr && discarded->why == fala::DiscardWhy::empty_audio;
    }));
    CHECK(fala::window_view(harness.window(), kT0).rows.empty());
    CHECK(std::string(fala::paint_notch(done).line) == "Descartada");
    CHECK(fala::paint_notch(done).meta == "áudio vazio");
  }
  {
    Harness harness;
    harness.speech.kind = fala::TranscriptKind::failed;
    auto done = toque(harness, kT0);
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      const auto* discarded = std::get_if<fala::NoticeDiscarded>(&notice);
      return discarded != nullptr && discarded->why == fala::DiscardWhy::model_failed;
    }));
    CHECK(std::string(fala::paint_notch(done).line) == "Descartada");
    CHECK(fala::paint_notch(done).phrase == "O modelo falhou.");
    CHECK(std::string(fala::paint_notch(done).control) == "Tentar de novo");
  }
  {
    Harness harness;
    harness.speech.kind = fala::TranscriptKind::marks_only;
    auto done = toque(harness, kT0);
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      const auto* discarded = std::get_if<fala::NoticeDiscarded>(&notice);
      return discarded != nullptr && discarded->why == fala::DiscardWhy::model_failed;
    }));
    CHECK(fala::window_view(harness.window(), kT0).rows.empty());
    CHECK(std::string(fala::paint_notch(done).phrase) == "O modelo falhou.");
    CHECK(harness.speech.calls == 1);
  }
  {
    Harness harness;
    toque(harness, kT0);
    auto tray = fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(3));
    const auto id = tray.rows[0].clip.id;
    CHECK(fala::window_copy(harness.window(), id) == fala::CopyResult::replaced);
    CHECK(harness.pasteboard.replaces == 1);
    CHECK(harness.pasteboard.borrows == 0);
    CHECK(fala::window_copy(harness.window(), id + 9) == fala::CopyResult::missing);
    auto gone = fala::window_delete(harness.window(), id, kT0 + std::chrono::milliseconds(4));
    CHECK(gone.rows.empty());
    CHECK(gone.notice == fala::TrayNotice::erased);
    CHECK(harness.clips.saved.size() == 1);
    const auto kept = fala::window_undo(harness.window(), kT0 + std::chrono::milliseconds(5));
    CHECK(kept.rows.size() == 1);
    CHECK(kept.rows[0].clip.id == id);
    CHECK(kept.notice == fala::TrayNotice::none);
    CHECK(harness.clips.saved.size() == 1);
  }
  {
    Harness harness;
    auto tray = fala::window_shortcut(harness.window(), kOther, kT0);
    CHECK(tray.shortcut == kOther);
    CHECK(tray.listen.count(kOther) == 1);
    auto started =
        fala::shortcut_edge(harness.top(), kOther, fala::Edge::down, kT0 + std::chrono::milliseconds(1));
    CHECK(started.consumed);
    CHECK(std::holds_alternative<fala::CardListening>(started.card));
    CHECK(harness.mic.starts == 1);
  }
  {
    const auto now = kT0 + limits.prazo() + std::chrono::hours(1);
    Harness harness([&](Harness& self) {
      self.clips.saved.push_back(fala::Clip{4, self.speech.make("velho"), kT0});
    });
    CHECK(fala::window_view(harness.window(), now).rows.empty());
  }
  {
    Harness harness([&](Harness& self) {
      for (std::size_t id = 1; id <= limits.teto() + 1; ++id) {
        self.clips.saved.push_back(fala::Clip{id, self.speech.make("recorte"), kT0});
      }
    });
    auto tray = fala::window_view(harness.window(), kT0);
    CHECK(tray.rows.size() == limits.teto());
    CHECK(tray.rows.front().clip.id == limits.teto() + 1);
    CHECK(harness.clips.saved.size() == limits.teto());
  }
  {
    Harness harness([&](Harness& self) {
      self.clips.saved.push_back(fala::Clip{1, self.speech.make("velho"), kT0});
      for (std::size_t id = 2; id <= limits.teto() + 1; ++id) {
        self.clips.saved.push_back(
            fala::Clip{id, self.speech.make("recorte"), kT0 + limits.prazo() + std::chrono::hours(1)});
      }
    });
    const auto now = kT0 + limits.prazo() + std::chrono::hours(1);
    auto tray = fala::window_view(harness.window(), now);
    CHECK(tray.rows.size() == limits.teto());
    CHECK(tray.rows.front().clip.id == limits.teto() + 1);
    for (const auto& row : tray.rows) {
      CHECK(row.clip.id != 1);
    }
    CHECK(harness.clips.saved.size() == limits.teto());
  }
  {
    Harness harness;
    harness.models.is_ready = false;
    CHECK(harness.gate().first_screen() == fala::FirstScreen::model);
    const auto* model = std::get_if<fala::GateBlocked>(&harness.painted.gate);
    CHECK(model != nullptr);
    CHECK(model->missing.count(fala::Blocker::model) == 1);
    CHECK(model->missing.size() == 1);
    harness.models.is_ready = true;
    harness.permissions.blockers = {fala::Blocker::microphone};
    CHECK(harness.gate().first_screen() == fala::FirstScreen::permissions);
    const auto* permission = std::get_if<fala::GateBlocked>(&harness.painted.gate);
    CHECK(permission != nullptr);
    CHECK(permission->missing.count(fala::Blocker::microphone) == 1);
    CHECK(permission->missing.count(fala::Blocker::accessibility) == 0);
    CHECK(permission->missing.size() == 1);
    harness.models.is_ready = false;
    CHECK(harness.gate().first_screen() == fala::FirstScreen::model);
    const auto* both = std::get_if<fala::GateBlocked>(&harness.painted.gate);
    CHECK(both != nullptr);
    CHECK(both->missing.count(fala::Blocker::model) == 1);
    CHECK(both->missing.count(fala::Blocker::microphone) == 0);
  }
  {
    Harness harness;
    harness.models.fetch_result = fala::FetchStart::failed;
    auto picture = harness.gate().pull();
    CHECK(std::holds_alternative<fala::GateFetchFailed>(picture.gate));
  }
  {
    fala::Picture picture;
    picture.card = fala::CardIdle{fala::NoticeColaDidNotEnter{1}};
    CHECK(std::string(fala::paint_notch(picture).line) == "Guardada");
    CHECK(fala::paint_notch(picture).sub == "O texto ficou na bandeja.");
  }
  {
    Harness harness;
    CHECK(harness.clock.armed == 1);
    CHECK(fala::eta_minutes(std::chrono::seconds(2), std::chrono::seconds(2), 100, 1000) == -1);
    CHECK(fala::eta_minutes(std::chrono::seconds(4), std::chrono::seconds(10), 50, 100) == 1);
    CHECK(fala::eta_minutes(std::chrono::seconds(4), std::chrono::seconds(10), 50, 301) == 2);
  }
  {
    Harness harness;
    auto ignored = fala::tap_key(harness.top(), kOther, fala::Edge::down, kT0);
    CHECK(!fala::swallowed(ignored));
    CHECK(harness.mic.starts == 0);
    auto started = fala::tap_key(harness.top(), kShortcut, fala::Edge::down, kT0);
    CHECK(fala::swallowed(started));
    auto done = fala::tap_escape(harness.top(), kT0 + std::chrono::milliseconds(1));
    CHECK(notice_is(done, [](const fala::Notice& notice) {
      const auto* discarded = std::get_if<fala::NoticeDiscarded>(&notice);
      return discarded != nullptr && discarded->why == fala::DiscardWhy::cancelled;
    }));
  }
  {
    fala::GateBlocked both;
    both.missing = {fala::Blocker::microphone};
    auto blank = fala::paint_gate(both);
    CHECK(blank.lines.size() == 2);
    CHECK(blank.blockers.size() == 2);
    CHECK(blank.blockers[0] == fala::Blocker::microphone);
    CHECK(blank.blockers[1] == fala::Blocker::accessibility);
    CHECK(std::string(blank.lines[0]) == "Microfone");
    CHECK(std::string(blank.lines[1]) == "Acessibilidade");
    CHECK(std::string(blank.control) == "Continuar");
    fala::GateBlocked model;
    model.missing = {fala::Blocker::model};
    auto download = fala::paint_gate(model);
    CHECK(download.lines.size() == 1);
    CHECK(download.blockers.size() == 1);
    CHECK(download.blockers[0] == fala::Blocker::model);
    CHECK(std::string(download.lines[0]) == "O Fala! precisa do modelo neste Mac.");
    CHECK(std::string(download.control) == "Baixar");
    fala::GateFetchFailed failed;
    auto again = fala::paint_gate(failed);
    CHECK(std::string(again.lines[0]) == "O download falhou");
    CHECK(std::string(again.control) == "Tentar de novo");
  }
  {
    Harness harness;
    harness.models.is_ready = false;
    auto blocked = fala::notch_edge(harness.top(), fala::Edge::down, kT0);
    CHECK(harness.mic.starts == 0);
    CHECK(std::holds_alternative<fala::GateBlocked>(blocked.gate));
    CHECK(fala::window_view(harness.window(), kT0).rows.empty());
  }
  {
    Harness harness;
    harness.field.fail_write = true;
    bool left = false;
    try {
      toque(harness, kT0);
    } catch (const std::runtime_error&) {
      left = true;
    }
    CHECK(left);
    auto tray = fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(3));
    CHECK(tray.rows.size() == 1);
    CHECK(harness.pasteboard.borrows == 0);
    CHECK(!has_marker(tray.rows[0].clip.text.value()));
  }
  {
    Harness harness;
    harness.speech.hold = true;
    auto writing = toque(harness, kT0);
    CHECK(std::holds_alternative<fala::CardWriting>(writing.card));
    CHECK(harness.paints == 0);
    harness.speech.finish();
    CHECK(harness.paints == 1);
    CHECK(notice_is(harness.painted, [](const fala::Notice& notice) {
      return std::holds_alternative<fala::NoticeDelivered>(notice);
    }));
  }
  {
    fala::Picture listening;
    listening.card = fala::CardListening{};
    listening.chime = true;
    listening.accent = fala::AccentState{};
    auto card = fala::paint_card(listening);
    CHECK(std::string(card.ground) == "preto");
    CHECK(card.fits_camera_line);
    CHECK(card.chime);
    CHECK(std::holds_alternative<fala::AccentState>(card.accent));
    CHECK(std::string(card.line) == "Ouvindo");
    listening.chime = false;
    CHECK(!fala::paint_card(listening).chime);
    fala::Picture writing;
    writing.card = fala::CardWriting{};
    writing.chime = false;
    auto later = fala::paint_card(writing);
    CHECK(!later.fits_camera_line);
    CHECK(!later.chime);
    CHECK(std::string(later.ground) == "preto");
  }
  {
    Harness harness;
    auto from_notch = fala::notch_edge(harness.top(), fala::Edge::down, kT0);
    Harness other;
    auto from_menu = fala::menu_bar_edge(other.top(), fala::Edge::down, kT0);
    CHECK(from_notch.chime && from_menu.chime);
    CHECK(std::holds_alternative<fala::CardListening>(from_notch.card));
    CHECK(std::holds_alternative<fala::CardListening>(from_menu.card));
    CHECK(std::string(fala::paint_card(from_menu).line) == "Ouvindo");
  }
  {
    Harness harness;
    toque(harness, kT0);
    auto tray = fala::window_view(harness.window(), kT0 + std::chrono::milliseconds(3));
    auto left = fala::window_remaining(tray);
    CHECK(left.size() == tray.rows.size());
    CHECK(left[0] == tray.rows[0].remaining);
    CHECK(left[0] > fala::Duration::zero());
    for (const auto& line : fala::window_lines(tray)) {
      CHECK(line.find("perto") == std::string::npos);
    }
  }
}

bool line_has(const fala::Picture& picture, const char* piece) {
  for (const char* line : fala::paint_gate(picture.gate).lines) {
    if (line != nullptr && std::string(line).find(piece) != std::string::npos) {
      return true;
    }
  }
  return false;
}

void check_permissions_recheck() {
  Harness harness;
  harness.permissions.blockers = {fala::Blocker::accessibility, fala::Blocker::microphone};
  CHECK(harness.gate().first_screen() == fala::FirstScreen::permissions);
  CHECK(line_has(harness.painted, "Acessibilidade"));
  CHECK(line_has(harness.painted, "Microfone"));
  const auto* open = std::get_if<fala::GateBlocked>(&harness.painted.gate);
  CHECK(open != nullptr);
  CHECK(open->missing.count(fala::Blocker::microphone) == 1);
  CHECK(open->missing.count(fala::Blocker::accessibility) == 1);
  CHECK(open->missing.size() == 2);

  harness.permissions.blockers = {fala::Blocker::microphone};
  CHECK(harness.clock.fire);
  harness.clock.fire(kT0);
  const auto* narrowed = std::get_if<fala::GateBlocked>(&harness.painted.gate);
  CHECK(narrowed != nullptr);
  CHECK(narrowed->missing.size() == 1);
  CHECK(narrowed->missing.count(fala::Blocker::microphone) == 1);

  harness.permissions.blockers = {};
  const auto waiting = harness.gate().recheck();
  const auto* empty = std::get_if<fala::GateBlocked>(&waiting.gate);
  CHECK(empty != nullptr);
  CHECK(empty->missing.empty());
  const auto closed = harness.gate().begin();
  CHECK(std::holds_alternative<fala::GateClear>(closed.gate));
  CHECK(std::holds_alternative<fala::CardIdle>(closed.card));

  harness.models.is_ready = false;
  harness.permissions.blockers = {fala::Blocker::accessibility};
  CHECK(harness.gate().first_screen() == fala::FirstScreen::model);
  const auto* download = std::get_if<fala::GateBlocked>(&harness.painted.gate);
  CHECK(download != nullptr);
  CHECK(download->missing.size() == 1);
  CHECK(download->missing.count(fala::Blocker::model) == 1);
  CHECK(std::string(fala::paint_gate(harness.painted.gate).control) == "Baixar");
}

double fetching_fraction(const fala::Picture& picture) {
  const auto* fetching = std::get_if<fala::GateFetching>(&picture.gate);
  if (fetching == nullptr) {
    return -1;
  }
  return fetching->fraction;
}

void check_model_progress() {
  {
    Harness harness;
    harness.models.prog = {fala::ModelProgressKind::fetching, 0};
    auto started = harness.gate().pull();
    CHECK(std::holds_alternative<fala::GateFetching>(started.gate));
    CHECK(fetching_fraction(started) == 0);
    CHECK(harness.models.fetches == 1);

    harness.models.prog.fraction = 0.2;
    harness.models.notify();
    CHECK(fetching_fraction(harness.painted) == 0.2);
    harness.models.prog.fraction = 0.5;
    harness.models.notify();
    CHECK(fetching_fraction(harness.painted) == 0.5);
    harness.models.prog.fraction = 0.4;
    harness.models.notify();
    CHECK(fetching_fraction(harness.painted) == 0.5);

    harness.models.prog.kind = fala::ModelProgressKind::ready;
    harness.models.prog.fraction = 1;
    harness.models.notify();
    CHECK(std::holds_alternative<fala::GateReady>(harness.painted.gate));
    CHECK(std::holds_alternative<fala::CardIdle>(harness.painted.card));
    CHECK(harness.speech.preloads == 1);
    harness.models.notify();
    CHECK(harness.speech.preloads == 1);
    CHECK(std::holds_alternative<fala::GateReady>(harness.painted.gate));
    CHECK(std::holds_alternative<fala::GateClear>(harness.gate().begin().gate));
  }
  {
    Harness harness;
    harness.permissions.blockers = {fala::Blocker::microphone};
    harness.models.prog = {fala::ModelProgressKind::fetching, 0};
    CHECK(std::holds_alternative<fala::GateFetching>(harness.gate().pull().gate));
    harness.models.prog.kind = fala::ModelProgressKind::ready;
    harness.models.prog.fraction = 1;
    harness.models.notify();
    CHECK(std::holds_alternative<fala::GateReady>(harness.painted.gate));
    const auto opened = harness.gate().begin();
    const auto* blocked = std::get_if<fala::GateBlocked>(&opened.gate);
    CHECK(blocked != nullptr);
    CHECK(blocked != nullptr && blocked->missing.count(fala::Blocker::microphone) == 1);
    CHECK(blocked != nullptr && blocked->missing.size() == 1);
    const auto copy = fala::paint_gate(opened.gate);
    CHECK(copy.lines.size() == 2);
    CHECK(std::string(copy.lines[0]) == "Microfone");
    CHECK(harness.speech.preloads == 1);
    harness.models.notify();
    CHECK(harness.speech.preloads == 1);
  }
  {
    Harness harness;
    harness.models.prog = {fala::ModelProgressKind::fetching, 0};
    CHECK(std::holds_alternative<fala::GateFetching>(harness.gate().pull().gate));
    harness.models.prog.kind = fala::ModelProgressKind::failed;
    harness.models.notify();
    CHECK(std::holds_alternative<fala::GateFetchFailed>(harness.painted.gate));
    const auto before = harness.models.fetches;
    harness.models.prog = {fala::ModelProgressKind::fetching, 0};
    auto retry = harness.gate().pull();
    CHECK(harness.models.fetches == before + 1);
    CHECK(std::holds_alternative<fala::GateFetching>(retry.gate));
  }
  {
    FakeMic mic;
    FakeField field;
    FakePasteboard pasteboard;
    FakeSpeech speech;
    FakeModels models;
    FakePermissions permissions;
    FakeClipStore clips;
    FakeClock clock;
    int paints = 0;
    fala::Deps deps;
    deps.mic = &mic;
    deps.field = &field;
    deps.pasteboard = &pasteboard;
    deps.speech = &speech;
    deps.models = &models;
    deps.permissions = &permissions;
    deps.clips = &clips;
    deps.clock = &clock;
    deps.default_shortcut = kShortcut;
    auto surfaces = fala::open(deps, [&](const fala::Picture&) { ++paints; });
    models.prog = {fala::ModelProgressKind::fetching, 0};
    CHECK(std::holds_alternative<fala::GateFetching>(surfaces.gate().pull().gate));
    models.prog.fraction = 0.2;
    models.notify();
    CHECK(paints == 1);
    auto late = models.changed;
    surfaces.impl.reset();
    late();
    CHECK(paints == 1);
  }
}

}  // namespace

int main() {
  try {
    check_limits();
    check_undo();
    check_model_progress();
    check_permissions_recheck();
    check_delivered();
    check_reopened();
    check_highlight();
    check_held();
    check_discarded();
    check_chord();
    check_fold();
    check_closed_paths(fala::Limits{});
    const auto dir = std::filesystem::temp_directory_path() / "fala-dominio-bandeja";
    std::filesystem::remove_all(dir);
    {
      fala::FileTray tray(dir);
      Harness harness({}, &tray);
      toque(harness, kT0);
      CHECK(tray.load().size() == 1);
      CHECK(tray.load()[0].text.value().find(kMarker) == std::string::npos);
      const auto id = tray.load()[0].id;
      fala::window_delete(harness.window(), id, kT0 + std::chrono::milliseconds(4));
      CHECK(tray.load().size() == 1);
      fala::window_commit_delete(harness.window(), kT0 + std::chrono::milliseconds(5));
      CHECK(tray.load().empty());
    }
    std::filesystem::remove_all(dir);
  } catch (const std::exception& error) {
    std::cerr << "FAIL " << error.what() << "\n";
    return 1;
  }
  if (g_fails != 0) {
    std::cerr << g_fails << " checks failed\n";
    return 1;
  }
  std::cout << "take_fake ok. delivered, held, discarded. audio is not in the clip.\n";
  return 0;
}
