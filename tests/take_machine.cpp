#include "fala/limits.hpp"
#include "fala/root.hpp"
#include "ports/disk.hpp"
#include "ports/machine.hpp"
#include "ports/models.hpp"
#include "ports/speech.hpp"
#include "surfaces/gate.hpp"
#include "surfaces/window.hpp"

#include <ApplicationServices/ApplicationServices.h>
#include <Carbon/Carbon.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <mutex>
#include <filesystem>
#include <fstream>
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <limits>
#include <spawn.h>
#include <stdexcept>
#include <string>
#include <thread>
#include <unistd.h>
#include <poll.h>
#include <signal.h>
#include <sys/wait.h>
#include <vector>

extern char** environ;
extern "C" bool activate_process(int pid);
extern "C" AXUIElementRef focused_app_copy(void);
extern "C" void focus_self(void);

namespace {

void check(bool ok, const char* text) {
  if (!ok) {
    throw std::runtime_error(text);
  }
}

#define CHECK(...) check(static_cast<bool>(__VA_ARGS__), #__VA_ARGS__)

const auto kT0 = std::chrono::system_clock::now();

class OpenPermissions : public fala::Permissions {
 public:
  std::set<fala::Blocker> missing(fala::Source, fala::Key) override { return {}; }
};

class WordsSpeech : public fala::Speech {
 public:
  explicit WordsSpeech(std::string words) : words_(std::move(words)) {}
  void transcribe(fala::Audio, fala::Cancel cancel, std::function<void(fala::TakeId, fala::Transcript)> done) override {
    fala::Transcript transcript;
    transcript.kind = fala::TranscriptKind::words;
    transcript.words = plain(words_);
    done(cancel.value, std::move(transcript));
  }
  void abandon(fala::Cancel) override {}

 private:
  std::string words_;
};

class SilentSpeech : public fala::Speech {
 public:
  void transcribe(fala::Audio, fala::Cancel, std::function<void(fala::TakeId, fala::Transcript)>) override {}
  void abandon(fala::Cancel) override {}
};

class SlotMic : public fala::Mic {
 public:
  void arm(fala::Audio audio) { audio_ = std::move(audio); }
  void start() override {}
  fala::Audio stop() override { return audio_; }
  bool silent(const fala::Audio& audio) override { return fala::samples_silent(audio); }

 private:
  fala::Audio audio_;
};

class CorpusMic : public fala::Mic {
 public:
  explicit CorpusMic(std::vector<fala::Audio> audios) : audios_(std::move(audios)) {}
  void start() override { ++starts; }
  fala::Audio stop() override {
    if (audios_.empty()) {
      return {};
    }
    const auto index = std::min(next_, audios_.size() - 1);
    ++next_;
    return audios_[index];
  }
  bool silent(const fala::Audio& audio) override { return fala::samples_silent(audio); }
  int starts = 0;

 private:
  std::vector<fala::Audio> audios_;
  std::size_t next_ = 0;
};

class CountMic : public fala::Mic {
 public:
  void start() override { ++starts; }
  fala::Audio stop() override {
    ++stops;
    // Meio segundo de onda quadrada a -12 dBFS: tem voz pelo limiar de silêncio.
    fala::Audio audio;
    for (int index = 0; index < 8000; ++index) {
      const std::int16_t value = (index / 20) % 2 == 0 ? 8000 : -8000;
      const auto bits = static_cast<std::uint16_t>(value);
      audio.bytes.push_back(static_cast<unsigned char>(bits & 0xff));
      audio.bytes.push_back(static_cast<unsigned char>(bits >> 8));
    }
    return audio;
  }
  bool silent(const fala::Audio& audio) override { return fala::samples_silent(audio); }
  int starts = 0;
  int stops = 0;
};

struct FieldHost {
  pid_t pid = -1;
  int in = -1;
  int out = -1;
  FieldHost() = default;
  FieldHost(pid_t pid_in, int in_fd, int out_fd) : pid(pid_in), in(in_fd), out(out_fd) {}
  FieldHost(const FieldHost&) = delete;
  FieldHost& operator=(const FieldHost&) = delete;
  FieldHost(FieldHost&& other) noexcept : pid(other.pid), in(other.in), out(other.out) {
    other.pid = -1;
    other.in = -1;
    other.out = -1;
  }
  FieldHost& operator=(FieldHost&& other) noexcept {
    if (this != &other) {
      this->~FieldHost();
      pid = other.pid;
      in = other.in;
      out = other.out;
      other.pid = -1;
      other.in = -1;
      other.out = -1;
    }
    return *this;
  }
  ~FieldHost() {
    if (in >= 0) {
      const char quit[] = "quit\n";
      (void)write(in, quit, sizeof quit - 1);
      close(in);
    }
    if (out >= 0) {
      close(out);
    }
    if (pid > 0) {
      kill(pid, SIGTERM);
      waitpid(pid, nullptr, 0);
    }
  }
};

std::string read_line(int fd) {
  std::string line;
  const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(5);
  while (std::chrono::steady_clock::now() < deadline) {
    pollfd slot{fd, POLLIN, 0};
    if (poll(&slot, 1, 100) <= 0) {
      continue;
    }
    char byte = 0;
    if (read(fd, &byte, 1) != 1) {
      break;
    }
    if (byte == '\n') {
      return line;
    }
    line.push_back(byte);
  }
  return line;
}

FieldHost open_host(bool longo = false) {
  int in_pipe[2] = {-1, -1};
  int out_pipe[2] = {-1, -1};
  pipe(in_pipe);
  pipe(out_pipe);
  posix_spawn_file_actions_t actions;
  posix_spawn_file_actions_init(&actions);
  posix_spawn_file_actions_adddup2(&actions, in_pipe[0], STDIN_FILENO);
  posix_spawn_file_actions_adddup2(&actions, out_pipe[1], STDOUT_FILENO);
  posix_spawn_file_actions_addclose(&actions, in_pipe[1]);
  posix_spawn_file_actions_addclose(&actions, out_pipe[0]);
  pid_t pid = -1;
  char* argv[] = {const_cast<char*>("./tests/field_host"), const_cast<char*>("longo"), nullptr};
  if (!longo) {
    argv[1] = nullptr;
  }
  posix_spawn(&pid, "./tests/field_host", &actions, nullptr, argv, environ);
  posix_spawn_file_actions_destroy(&actions);
  close(in_pipe[0]);
  close(out_pipe[1]);
  FieldHost host{pid, in_pipe[1], out_pipe[0]};
  if (read_line(host.out).rfind("READY", 0) != 0) {
    throw std::runtime_error("campo sem READY");
  }
  return host;
}

void show_host(FieldHost& host, const char* mode) {
  const std::string line = std::string(mode) + "\n";
  if (write(host.in, line.data(), line.size()) != static_cast<ssize_t>(line.size())) {
    throw std::runtime_error("campo sem modo");
  }
  if (read_line(host.out).rfind("READY", 0) != 0) {
    throw std::runtime_error("campo sem READY");
  }
}

bool front_is(pid_t pid) {
  AXUIElementRef app = focused_app_copy();
  const AXError error = app != nullptr ? kAXErrorSuccess : kAXErrorFailure;
  if (error != kAXErrorSuccess || app == nullptr) {
    return false;
  }
  pid_t front = 0;
  const bool got = AXUIElementGetPid(app, &front) == kAXErrorSuccess;
  CFRelease(app);
  return got && front == pid;
}

bool wait_front(pid_t pid) {
  const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(5);
  while (std::chrono::steady_clock::now() < deadline) {
    activate_process(static_cast<int>(pid));
    if (front_is(pid)) {
      return true;
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(80));
  }
  return false;
}

std::string cf_string(CFTypeRef value) {
  if (value == nullptr || CFGetTypeID(value) != CFStringGetTypeID()) {
    return {};
  }
  char buffer[4096];
  if (!CFStringGetCString((CFStringRef)value, buffer, sizeof buffer, kCFStringEncodingUTF8)) {
    return {};
  }
  return buffer;
}

std::string focused_value() {
  AXUIElementRef app = focused_app_copy();
  if (app == nullptr) {
    return {};
  }
  AXUIElementRef focused = nullptr;
  AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute, (CFTypeRef*)&focused);
  CFRelease(app);
  if (focused == nullptr) {
    return {};
  }
  CFTypeRef value = nullptr;
  std::string text;
  if (AXUIElementCopyAttributeValue(focused, kAXValueAttribute, &value) == kAXErrorSuccess) {
    text = cf_string(value);
    if (value != nullptr) {
      CFRelease(value);
    }
  }
  CFRelease(focused);
  return text;
}

std::string host_field_value(pid_t pid) {
  AXUIElementRef app = AXUIElementCreateApplication(pid);
  if (app == nullptr) {
    return {};
  }
  AXUIElementRef focused = nullptr;
  const AXError error = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute, (CFTypeRef*)&focused);
  CFRelease(app);
  if (error != kAXErrorSuccess || focused == nullptr) {
    return {};
  }
  CFTypeRef value = nullptr;
  std::string text;
  if (AXUIElementCopyAttributeValue(focused, kAXValueAttribute, &value) == kAXErrorSuccess) {
    text = cf_string(value);
    if (value != nullptr) {
      CFRelease(value);
    }
  }
  CFRelease(focused);
  return text;
}

bool delivered(const fala::Picture& picture) {
  const auto* idle = std::get_if<fala::CardIdle>(&picture.card);
  return idle != nullptr && std::holds_alternative<fala::NoticeDelivered>(idle->notice);
}

bool held(const fala::Picture& picture) {
  const auto* idle = std::get_if<fala::CardIdle>(&picture.card);
  return idle != nullptr && std::holds_alternative<fala::NoticeHeld>(idle->notice);
}

bool discarded(const fala::Picture& picture) {
  const auto* idle = std::get_if<fala::CardIdle>(&picture.card);
  return idle != nullptr && std::holds_alternative<fala::NoticeDiscarded>(idle->notice);
}

bool password_notice(const fala::Picture& picture) {
  const auto* idle = std::get_if<fala::CardIdle>(&picture.card);
  return idle != nullptr && std::holds_alternative<fala::NoticePassword>(idle->notice);
}

fala::Picture notch_take(fala::Top& top, fala::Instant now) {
  top.gesture(fala::Source::notch(), fala::Edge::down, now);
  top.gesture(fala::Source::notch(), fala::Edge::up, now + std::chrono::milliseconds(1));
  return top.gesture(fala::Source::notch(), fala::Edge::down, now + std::chrono::milliseconds(2));
}

fala::Audio corpus_pcm(const char* name) {
  std::ifstream in(std::string("proof/corpus/") + name, std::ios::binary);
  std::vector<unsigned char> file((std::istreambuf_iterator<char>(in)), {});
  for (std::size_t index = 12; index + 8 <= file.size();) {
    const std::string id(file.begin() + static_cast<std::ptrdiff_t>(index),
                         file.begin() + static_cast<std::ptrdiff_t>(index + 4));
    const std::uint32_t size = static_cast<std::uint32_t>(file[index + 4]) |
                               (static_cast<std::uint32_t>(file[index + 5]) << 8) |
                               (static_cast<std::uint32_t>(file[index + 6]) << 16) |
                               (static_cast<std::uint32_t>(file[index + 7]) << 24);
    if (id == "data") {
      return fala::Audio{std::vector<unsigned char>(file.begin() + static_cast<std::ptrdiff_t>(index + 8),
                                                    file.begin() + static_cast<std::ptrdiff_t>(index + 8 + size))};
    }
    index += 8 + size;
  }
  throw std::runtime_error("corpus sem pcm");
}

struct Bench {
  CountMic mic;
  fala::AxField field;
  fala::NsPasteboard board{"fala.teste.cenario"};
  WordsSpeech speech{"ola"};
  OpenPermissions permissions;
  fala::LocalModels models{fala::named_model("proof/models")};
  fala::FileTray tray;
  fala::IdleClock clock;
  fala::Surfaces surfaces;

  explicit Bench(const std::filesystem::path& dir, fala::Speech* speech_port = nullptr)
      : tray(dir),
        surfaces(fala::open(deps(speech_port == nullptr ? &speech : speech_port), [](const fala::Picture&) {})) {}

  fala::Deps deps(fala::Speech* speech_port) {
    fala::Deps out;
    out.mic = &mic;
    out.field = &field;
    out.pasteboard = &board;
    out.speech = speech_port;
    out.models = &models;
    out.permissions = &permissions;
    out.clips = &tray;
    out.clock = &clock;
    out.default_shortcut = fala::right_option_key();
    return out;
  }
};

void check_left_option() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-tecla";
  std::filesystem::remove_all(dir);
  Bench bench(dir);
  const auto before = bench.mic.starts;
  const auto picture =
      bench.surfaces.top().gesture(fala::Source::from_key(fala::Key{kVK_Option}), fala::Edge::down, kT0);
  CHECK(picture.consumed == false);
  CHECK(bench.mic.starts == before);
  std::filesystem::remove_all(dir);
}

void check_password() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-senha";
  std::filesystem::remove_all(dir);
  Bench bench(dir);
  auto host = open_host();
  show_host(host, "password");
  CHECK(wait_front(host.pid));
  const auto before = bench.board.string();
  const auto picture = bench.surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, kT0);
  CHECK(password_notice(picture));
  CHECK(bench.mic.starts == 0);
  CHECK(bench.board.string() == before);
  CHECK(bench.tray.load().empty());
  std::filesystem::remove_all(dir);
}

void check_no_field() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-sem-campo";
  std::filesystem::remove_all(dir);
  Bench bench(dir);
  bench.board.replace(fala::accept_plain("antes").value());
  focus_self();
  CHECK(front_is(getpid()));
  const auto picture = notch_take(bench.surfaces.top(), kT0);
  CHECK(held(picture));
  CHECK(bench.board.string() == "antes");
  CHECK(bench.tray.load().size() == 1);
  std::filesystem::remove_all(dir);
}

void check_focus_moved() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-foco";
  std::filesystem::remove_all(dir);
  Bench bench(dir);
  auto host = open_host();
  show_host(host, "empty");
  CHECK(wait_front(host.pid));
  bench.board.replace(fala::accept_plain("antes").value());
  bench.surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, kT0);
  focus_self();
  bench.surfaces.top().gesture(fala::Source::notch(), fala::Edge::up, kT0 + std::chrono::milliseconds(1));
  const auto picture =
      bench.surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, kT0 + std::chrono::milliseconds(2));
  CHECK(held(picture));
  CHECK(wait_front(host.pid));
  CHECK(focused_value().empty());
  CHECK(bench.board.string() == "antes");
  std::filesystem::remove_all(dir);
}

void check_escape() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-esc";
  std::filesystem::remove_all(dir);
  Bench bench(dir);
  bench.surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, kT0);
  const auto picture = bench.surfaces.top().cancel(kT0 + std::chrono::milliseconds(1));
  CHECK(discarded(picture));
  CHECK(bench.tray.load().empty());
  CHECK(bench.mic.stops == 1);
  std::filesystem::remove_all(dir);
}

void check_silence() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-silencio";
  std::filesystem::remove_all(dir);
  class ZeroMic : public fala::Mic {
   public:
    void start() override {}
    fala::Audio stop() override { return {}; }
    bool silent(const fala::Audio& audio) override { return fala::samples_silent(audio); }
  };
  ZeroMic zero;
  WordsSpeech speech{"ola"};
  OpenPermissions permissions;
  fala::AxField field;
  fala::NsPasteboard board{"fala.teste.silencio"};
  fala::FileTray tray(dir);
  fala::IdleClock clock;
  fala::LocalModels models{fala::named_model("proof/models")};
  fala::Deps deps;
  deps.mic = &zero;
  deps.field = &field;
  deps.pasteboard = &board;
  deps.speech = &speech;
  deps.models = &models;
  deps.permissions = &permissions;
  deps.clips = &tray;
  deps.clock = &clock;
  deps.default_shortcut = fala::right_option_key();
  auto surfaces = fala::open(deps, [](const fala::Picture&) {});
  const auto picture = notch_take(surfaces.top(), kT0);
  CHECK(discarded(picture));
  const auto* idle = std::get_if<fala::CardIdle>(&picture.card);
  CHECK(idle != nullptr);
  const auto* notice = std::get_if<fala::NoticeDiscarded>(&idle->notice);
  CHECK(notice != nullptr && notice->why == fala::DiscardWhy::empty_audio);
  CHECK(tray.load().empty());
  std::filesystem::remove_all(dir);
}

void check_model_failed() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-falha";
  std::filesystem::remove_all(dir);
  auto host = open_host();
  show_host(host, "empty");
  CHECK(wait_front(host.pid));
  CountMic mic;
  fala::AxField field;
  fala::NsPasteboard board{"fala.teste.falha"};
  board.replace(fala::accept_plain("antes").value());
  fala::MtmdSpeech speech{"/nonexistent/weights.gguf", "/nonexistent/projector.gguf"};
  OpenPermissions permissions;
  fala::FileTray tray(dir);
  fala::IdleClock clock;
  fala::LocalModels models{fala::named_model("proof/models")};
  fala::Deps deps;
  deps.mic = &mic;
  deps.field = &field;
  deps.pasteboard = &board;
  deps.speech = &speech;
  deps.models = &models;
  deps.permissions = &permissions;
  deps.clips = &tray;
  deps.clock = &clock;
  deps.default_shortcut = fala::right_option_key();
  std::mutex paint_mu;
  fala::Picture painted;
  auto surfaces = fala::open(deps, [&](const fala::Picture& picture) {
    std::lock_guard<std::mutex> lock(paint_mu);
    painted = picture;
  });
  const auto picture = notch_take(surfaces.top(), kT0);
  CHECK(std::holds_alternative<fala::CardWriting>(picture.card));
  const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(5);
  while (std::chrono::steady_clock::now() < deadline) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
    std::lock_guard<std::mutex> lock(paint_mu);
    if (discarded(painted)) {
      break;
    }
  }
  CHECK(discarded(painted));
  CHECK(tray.load().empty());
  CHECK(board.string() == "antes");
  CHECK(wait_front(host.pid));
  CHECK(focused_value().empty());
  std::filesystem::remove_all(dir);
}

void check_writing_blocks_second_take() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-uma";
  std::filesystem::remove_all(dir);
  SilentSpeech speech;
  Bench bench(dir, &speech);
  auto host = open_host();
  CHECK(wait_front(host.pid));
  bench.surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, kT0);
  bench.surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, kT0 + std::chrono::milliseconds(1));
  CHECK(bench.mic.starts == 1);
  bench.surfaces.top().gesture(fala::Source::notch(), fala::Edge::up, kT0 + std::chrono::milliseconds(2));
  const auto writing =
      bench.surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, kT0 + std::chrono::milliseconds(3));
  CHECK(std::holds_alternative<fala::CardWriting>(writing.card));
  const auto again =
      bench.surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, kT0 + std::chrono::milliseconds(4));
  CHECK(std::holds_alternative<fala::CardWriting>(again.card));
  CHECK(bench.mic.starts == 1);
  const auto cola = bench.surfaces.top().cola(1, kT0 + std::chrono::milliseconds(5));
  CHECK(std::holds_alternative<fala::CardWriting>(cola.card));
  CHECK(bench.tray.load().empty());
  std::filesystem::remove_all(dir);
}

void check_ceiling() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-teto";
  std::filesystem::remove_all(dir);
  Bench bench(dir);
  auto host = open_host();
  show_host(host, "empty");
  CHECK(wait_front(host.pid));
  const fala::Limits limits;
  bench.surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, kT0);
  const auto tray = fala::window_view(bench.surfaces.window(), kT0 + limits.ceiling());
  CHECK(tray.rows.size() == 1);
  const auto picture = bench.surfaces.gate().pull();
  std::cout << "ceiling field received: " << focused_value() << "\n";
  CHECK(delivered(picture) || held(picture) || discarded(picture));
  CHECK(delivered(picture));
  std::filesystem::remove_all(dir);
}

void check_prazo_closed() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-prazo";
  std::filesystem::remove_all(dir);
  const fala::Limits limits;
  const auto born = kT0 - limits.prazo() - std::chrono::milliseconds(20);
  {
    Bench bench(dir);
    focus_self();
    CHECK(front_is(getpid()));
    notch_take(bench.surfaces.top(), born);
    CHECK(bench.tray.load().size() == 1);
  }
  Bench again(dir);
  const auto tray = fala::window_view(again.surfaces.window(), kT0);
  CHECK(tray.rows.empty());
  CHECK(again.tray.load().empty());
  std::filesystem::remove_all(dir);
}

void check_copy_delete_and_cola() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-cola";
  std::filesystem::remove_all(dir);
  Bench bench(dir);
  auto host = open_host();
  show_host(host, "empty");
  CHECK(wait_front(host.pid));
  bench.board.replace(fala::accept_plain("antes").value());
  const auto picture = notch_take(bench.surfaces.top(), kT0);
  std::cout << "cola field received: " << focused_value() << "\n";
  CHECK(delivered(picture));
  CHECK(bench.tray.load().size() == 1);
  const auto clip = bench.tray.load()[0];
  const auto born = clip.born;
  const auto id = clip.id;
  const auto front_before = front_is(host.pid);
  const auto cola = bench.surfaces.top().cola(id, kT0 + std::chrono::milliseconds(3));
  CHECK(std::holds_alternative<fala::AccentPhrase>(cola.accent));
  CHECK(front_is(host.pid));
  CHECK(front_before);
  CHECK(bench.tray.load().size() == 1);
  CHECK(bench.tray.load()[0].born == born);
  CHECK(bench.tray.load()[0].id == id);
  const auto again = bench.surfaces.top().cola(id, kT0 + std::chrono::milliseconds(4));
  CHECK(std::holds_alternative<fala::AccentPhrase>(again.accent));
  CHECK(bench.tray.load()[0].born == born);
  CHECK(bench.tray.load()[0].id == id);
  CHECK(fala::window_copy(bench.surfaces.window(), id) == fala::CopyResult::replaced);
  CHECK(bench.board.string() == clip.text.value());
  fala::window_delete(bench.surfaces.window(), id, kT0 + std::chrono::milliseconds(5));
  CHECK(bench.tray.load().size() == 1);
  fala::window_commit_delete(bench.surfaces.window(), kT0 + std::chrono::milliseconds(6));
  CHECK(bench.tray.load().empty());
  std::filesystem::remove_all(dir);
}

void check_download() {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa5-download";
  std::filesystem::remove_all(dir);
  std::filesystem::create_directories(dir);
  fala::ModelSpec spec;
  spec.weights = dir / "peso.gguf";
  spec.projector = dir / "projetor.gguf";
  spec.weights_bytes = std::numeric_limits<std::uint64_t>::max() / 4;
  spec.projector_bytes = 1024;
  spec.weights_url = "http://127.0.0.1:9/peso";
  spec.projector_url = "http://127.0.0.1:9/projetor";
  spec.weights_sha256 = std::string(64, 'a');
  spec.projector_sha256 = std::string(64, 'b');
  fala::LocalModels models{spec};
  CHECK(!models.ready());
  CHECK(models.fetch() == fala::FetchStart::failed);
  OpenPermissions permissions;
  CountMic mic;
  fala::AxField field;
  fala::NsPasteboard board{"fala.teste.download"};
  WordsSpeech speech{"ola"};
  fala::FileTray tray(dir / "bandeja");
  fala::IdleClock clock;
  fala::Deps deps;
  deps.mic = &mic;
  deps.field = &field;
  deps.pasteboard = &board;
  deps.speech = &speech;
  deps.models = &models;
  deps.permissions = &permissions;
  deps.clips = &tray;
  deps.clock = &clock;
  deps.default_shortcut = fala::right_option_key();
  auto surfaces = fala::open(deps, [](const fala::Picture&) {});
  const auto picture = surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, kT0);
  CHECK(mic.starts == 0);
  CHECK(std::holds_alternative<fala::GateBlocked>(picture.gate));
  const auto retry = surfaces.gate().pull();
  const auto painted = fala::paint_gate(retry.gate);
  CHECK(painted.control != nullptr);
  CHECK(std::string(painted.control) == "Tentar de novo");
  std::filesystem::remove_all(dir);
}

void check_corpus_take(const std::filesystem::path& models) {
  const auto dir = std::filesystem::temp_directory_path() / "fala-etapa4-tomada";
  std::filesystem::remove_all(dir);
  auto host = open_host();
  show_host(host, "empty");
  CHECK(wait_front(host.pid));
  fala::Machine machine{models, dir, "fala.teste.tomada"};
  CHECK(machine.models.ready());
  const auto loaded = std::chrono::steady_clock::now() + std::chrono::seconds(180);
  while (machine.speech.loads() == 0 && std::chrono::steady_clock::now() < loaded) {
    std::this_thread::sleep_for(std::chrono::milliseconds(50));
  }
  CHECK(machine.speech.loads() == 1);
  std::cout << "medida carga " << machine.speech.load_seconds() << " s cargas " << machine.speech.loads()
            << std::endl;
  CorpusMic mic({corpus_pcm("curto-deploy.wav"), corpus_pcm("curto-review.wav")});
  auto deps = machine.deps();
  deps.mic = &mic;
  machine.pasteboard.replace(fala::accept_plain("antes").value());
  std::atomic<bool> hold{true};
  std::thread focus([&] {
    while (hold.load()) {
      activate_process(static_cast<int>(host.pid));
      std::this_thread::sleep_for(std::chrono::milliseconds(200));
    }
  });
  struct ReleaseFocus {
    std::atomic<bool>& hold;
    std::thread& focus;
    ~ReleaseFocus() {
      hold = false;
      if (focus.joinable()) {
        focus.join();
      }
    }
  } release{hold, focus};
  std::mutex paint_mu;
  fala::Picture painted;
  auto surfaces = fala::open(deps, [&](const fala::Picture& picture) {
    std::lock_guard<std::mutex> lock(paint_mu);
    painted = picture;
  });
  struct Measured {
    double ms = 0;
    fala::Picture picture;
    std::string field;
  };
  auto finish_take = [&](fala::Instant now) {
    {
      std::lock_guard<std::mutex> lock(paint_mu);
      painted = {};
    }
    surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, now);
    surfaces.top().gesture(fala::Source::notch(), fala::Edge::up, now + std::chrono::milliseconds(1));
    const auto ended = std::chrono::steady_clock::now();
    const auto writing =
        surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, now + std::chrono::milliseconds(2));
    CHECK(std::holds_alternative<fala::CardWriting>(writing.card));
    Measured measured;
    const auto deadline = ended + std::chrono::seconds(180);
    while (std::chrono::steady_clock::now() < deadline) {
      activate_process(static_cast<int>(host.pid));
      CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
      bool stopped = false;
      {
        std::lock_guard<std::mutex> lock(paint_mu);
        stopped = delivered(painted) || held(painted) || discarded(painted);
        if (stopped) {
          measured.picture = painted;
        }
      }
      if (!stopped) {
        continue;
      }
      if (discarded(measured.picture)) {
        measured.field = host_field_value(host.pid);
        measured.ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - ended).count();
        break;
      }
      measured.field = host_field_value(host.pid);
      if (delivered(measured.picture) && measured.field.empty()) {
        continue;
      }
      measured.ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - ended).count();
      break;
    }
    return measured;
  };
  const auto deploy = finish_take(kT0);
  const auto deploy_raw = machine.speech.last_raw();
  std::cout << "medida curto-deploy " << deploy.ms << " ms texto " << deploy.field << std::endl;
  std::cout << "medida curto-deploy bruto " << deploy_raw << std::endl;
  const auto expected = std::string("Avise ao time que o deploy ficou para amanhã.");
  CHECK(delivered(deploy.picture));
  CHECK(deploy.field == expected);
  CHECK(machine.clips.load().size() == 1);
  CHECK(machine.clips.load()[0].text.value() == expected);
  CHECK(deploy.picture.front.size() == 1);
  CHECK(deploy.picture.front[0].id == machine.clips.load()[0].id);
  CHECK(machine.pasteboard.string() == "antes");
  CHECK(machine.speech.loads() == 1);
  show_host(host, "empty");
  const auto review = finish_take(kT0 + std::chrono::seconds(30));
  const auto review_raw = machine.speech.last_raw();
  std::cout << "medida curto-review " << review.ms << " ms texto " << review.field << std::endl;
  std::cout << "medida curto-review bruto " << review_raw << std::endl;
  std::cout << "medida cargas " << machine.speech.loads() << std::endl;
  const auto review_expected = std::string("Mandar a nota do pull request para o financeiro hoje.");
  CHECK(delivered(review.picture));
  CHECK(review.field == review_expected);
  CHECK(machine.speech.loads() == 1);
  std::filesystem::remove_all(dir);
}

void check_compare(const std::filesystem::path& models) {
  const char* names[] = {"curto-deploy.wav", "curto-review.wav", "teto.wav", "vazio.wav"};
  FieldHost host = open_host(true);
  show_host(host, "empty");
  CHECK(wait_front(host.pid));
  const auto dir = std::filesystem::temp_directory_path() / "fala-comparar";
  std::filesystem::remove_all(dir);
  fala::Machine machine{models, dir, "fala.teste.comparar"};
  CHECK(machine.models.ready());
  const auto loaded = std::chrono::steady_clock::now() + std::chrono::seconds(180);
  while (machine.speech.loads() == 0 && std::chrono::steady_clock::now() < loaded) {
    std::this_thread::sleep_for(std::chrono::milliseconds(50));
  }
  CHECK(machine.speech.loads() == 1);
  std::cout << "comparar carga " << machine.speech.load_seconds() << " s" << std::endl;
  SlotMic mic;
  auto deps = machine.deps();
  deps.mic = &mic;
  std::atomic<bool> hold{true};
  std::thread focus([&] {
    while (hold.load()) {
      activate_process(static_cast<int>(host.pid));
      std::this_thread::sleep_for(std::chrono::milliseconds(100));
    }
  });
  struct ReleaseFocus {
    std::atomic<bool>& hold;
    std::thread& focus;
    ~ReleaseFocus() {
      hold = false;
      if (focus.joinable()) {
        focus.join();
      }
    }
  } release{hold, focus};
  std::mutex paint_mu;
  fala::Picture painted;
  auto surfaces = fala::open(deps, [&](const fala::Picture& picture) {
    std::lock_guard<std::mutex> lock(paint_mu);
    painted = picture;
  });
  struct Row {
    double ms = -1;
    const char* state = "aberta";
    std::string field;
  };
  auto one = [&](const char* mode, const char* name, fala::Instant now) {
    show_host(host, "empty");
    {
      std::lock_guard<std::mutex> lock(paint_mu);
      painted = {};
    }
    surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, now);
    surfaces.top().gesture(fala::Source::notch(), fala::Edge::up, now + std::chrono::milliseconds(1));
    const auto ended = std::chrono::steady_clock::now();
    const auto writing =
        surfaces.top().gesture(fala::Source::notch(), fala::Edge::down, now + std::chrono::milliseconds(2));
    Row row;
    if (discarded(writing)) {
      row.state = "descartada";
      row.field = host_field_value(host.pid);
      row.ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - ended).count();
      std::cout << "comparar " << mode << " " << name << " " << row.ms << " ms " << row.state
                << " marca=nao bruto=0 texto " << row.field << std::endl;
      return row;
    }
    CHECK(std::holds_alternative<fala::CardWriting>(writing.card));
    const auto deadline = ended + std::chrono::seconds(180);
    while (std::chrono::steady_clock::now() < deadline) {
      show_host(host, "foco");
      CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
      bool stopped = false;
      {
        std::lock_guard<std::mutex> lock(paint_mu);
        stopped = delivered(painted) || held(painted) || discarded(painted);
        if (stopped) {
          if (delivered(painted)) {
            row.state = "entregue";
          } else if (held(painted)) {
            row.state = "guardada";
          } else {
            row.state = "descartada";
          }
        }
      }
      if (!stopped) {
        continue;
      }
      row.field = host_field_value(host.pid);
      if (std::string(row.state) == "entregue" && row.field.empty()) {
        continue;
      }
      row.ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - ended).count();
      break;
    }
    const auto raw = machine.speech.last_raw();
    const bool mark = raw.find("<channel|>") != std::string::npos;
    std::cout << "comparar " << mode << " " << name << " " << row.ms << " ms " << row.state << " marca="
              << (mark ? "sim" : "nao") << " bruto=" << raw.size() << " texto " << row.field << std::endl;
    return row;
  };
  fala::Instant now = kT0;
  const char* modes[] = {"ligado", "desligado"};
  for (const char* mode : modes) {
    machine.speech.set_thinking(std::string(mode) == "ligado");
    for (const char* name : names) {
      mic.arm(corpus_pcm(name));
      auto row = one(mode, name, now);
      now += std::chrono::seconds(40);
      if (std::string(row.state) == "guardada") {
        mic.arm(corpus_pcm(name));
        row = one(mode, name, now);
        std::cout << "comparar retentativa " << mode << " " << name << std::endl;
        now += std::chrono::seconds(40);
      }
    }
  }
  CHECK(machine.speech.loads() == 1);
  std::filesystem::remove_all(dir);
}

void check_internet_sockets() {
  const std::string command = "lsof -nP -i -a -p " + std::to_string(getpid());
  FILE* pipe = popen(command.c_str(), "r");
  if (pipe == nullptr) {
    throw std::runtime_error("lsof");
  }
  std::string output;
  char buffer[512];
  while (std::fgets(buffer, sizeof buffer, pipe) != nullptr) {
    output += buffer;
  }
  pclose(pipe);
  std::string open;
  std::size_t start = 0;
  while (start < output.size()) {
    const auto end = output.find('\n', start);
    const auto stop = end == std::string::npos ? output.size() : end;
    const auto line = output.substr(start, stop - start);
    start = stop + (end == std::string::npos ? 0 : 1);
    if (line.empty() || line.rfind("COMMAND", 0) == 0) {
      continue;
    }
    open += line;
    open.push_back('\n');
  }
  if (!open.empty()) {
    std::cout << open;
    throw std::runtime_error("socket de internet aberto");
  }
  std::cout << "sockets de internet: nenhum\n";
}

}  // namespace

int main(int argc, char** argv) {
  try {
    const auto home = std::getenv("HOME") == nullptr ? std::filesystem::path() : std::filesystem::path(std::getenv("HOME"));
    if (argc > 1 && std::string(argv[1]) == "comparar") {
      const auto models = argc > 2 ? std::filesystem::path(argv[2]) : fala::model_directory(home);
      check_compare(models);
      std::cout << "comparar ok\n";
      return 0;
    }
    const auto models = argc > 1 ? std::filesystem::path(argv[1]) : fala::model_directory(home);
    check_left_option();
    check_password();
    check_no_field();
    check_focus_moved();
    check_escape();
    check_silence();
    check_model_failed();
    check_writing_blocks_second_take();
    check_ceiling();
    check_prazo_closed();
    check_copy_delete_and_cola();
    check_download();
    check_corpus_take(models);
    check_internet_sockets();
  } catch (const std::exception& error) {
    std::cerr << "FAIL " << error.what() << "\n";
    return 1;
  }
  std::cout << "machine ok. corpus take delivered. stage 5 scenarios ran. silence ends discarded.\n";
  return 0;
}
