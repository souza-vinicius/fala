#include "fala/ports.hpp"
#include "ports/disk.hpp"
#include "ports/field.hpp"
#include "ports/mic.hpp"
#include "ports/models.hpp"
#include "ports/pasteboard.hpp"
#include "ports/permissions.hpp"
#include "ports/speech.hpp"

#include <ApplicationServices/ApplicationServices.h>
#include <CoreServices/CoreServices.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <chrono>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <spawn.h>
#include <string>
#include <thread>
#include <unistd.h>
#include <poll.h>
#include <signal.h>
#include <sys/wait.h>

extern char** environ;
extern "C" bool activate_process(int pid);
extern "C" AXUIElementRef focused_app_copy(void);

namespace {

int g_fails = 0;

void check(bool ok, const char* text) {
  if (!ok) {
    std::cerr << "FAIL " << text << "\n";
    ++g_fails;
  }
}

#define CHECK(...) check(static_cast<bool>(__VA_ARGS__), #__VA_ARGS__)

fala::PlainText text_of(const std::string& value) {
  auto text = fala::accept_plain(value);
  if (!text) {
    throw std::runtime_error("plain recusou");
  }
  return *text;
}

struct TempDir {
  std::filesystem::path path;
  TempDir() {
    path = std::filesystem::temp_directory_path() / "fala-portas-teste";
    std::filesystem::remove_all(path);
    std::filesystem::create_directories(path);
  }
  ~TempDir() { std::filesystem::remove_all(path); }
};

void check_disk(const TempDir& temp) {
  const auto home = std::filesystem::path("/Users/pessoa");
  const auto placed = fala::tray_directory(home);
  CHECK(placed.filename() == "bandeja");
  CHECK(placed.string().find("Mobile Documents") == std::string::npos);
  CHECK(placed.string().find("iCloud") == std::string::npos);

  const auto dir = temp.path / "bandeja";
  const auto born = fala::Instant{std::chrono::seconds(1'700'000'000)};
  {
    fala::FileTray tray(dir);
    tray.replace_all({fala::Clip{3, text_of("texto da tomada"), born}});
  }
  {
    fala::FileTray tray(dir);
    const auto loaded = tray.load();
    CHECK(loaded.size() == 1);
    CHECK(loaded[0].id == 3);
    CHECK(loaded[0].text.value() == "texto da tomada");
    CHECK(loaded[0].born == born);
    tray.replace_all({});
    CHECK(tray.load().empty());
  }
  const auto file = dir / "bandeja";
  {
    std::ifstream in(file, std::ios::binary);
    std::string bytes((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    CHECK(bytes.find("AUDIO-MARKER") == std::string::npos);
  }
  {
    std::ofstream out(file, std::ios::binary | std::ios::trunc);
    auto write = [&](std::uint64_t value) {
      for (int shift = 0; shift < 8; ++shift) {
        const char byte = static_cast<char>((value >> (8 * shift)) & 0xff);
        out.write(&byte, 1);
      }
    };
    write(1);
    write(1);
    write(0);
    write(1);
    const char mark = '<';
    out.write(&mark, 1);
  }
  bool illegible = false;
  try {
    fala::FileTray tray(dir);
    tray.load();
  } catch (const std::runtime_error& error) {
    illegible = std::string(error.what()) == "recorte ilegível";
  }
  CHECK(illegible);

  const auto bytes = dir.string();
  CFURLRef url = CFURLCreateFromFileSystemRepresentation(
      kCFAllocatorDefault, reinterpret_cast<const UInt8*>(bytes.data()),
      static_cast<CFIndex>(bytes.size()), true);
  Boolean by_path = false;
  const Boolean excluded = url != nullptr && CSBackupIsItemExcluded(url, &by_path);
  if (url != nullptr) {
    CFRelease(url);
  }
  CHECK(excluded);
}

namespace audio_test {

constexpr double kRate = 16000;

void push(fala::Audio& audio, double sample) {
  const double clipped = std::max(-32768.0, std::min(32767.0, sample));
  const auto value = static_cast<std::uint16_t>(static_cast<std::int16_t>(std::lround(clipped)));
  audio.bytes.push_back(static_cast<unsigned char>(value & 0xff));
  audio.bytes.push_back(static_cast<unsigned char>(value >> 8));
}

double amplitude(double db) { return 32768.0 * std::pow(10.0, db / 20.0); }

// Ruído uniforme com RMS no nível pedido, sempre a mesma sequência.
fala::Audio noise(double seconds, double db, std::uint32_t seed = 7) {
  fala::Audio audio;
  const double peak = amplitude(db) * std::sqrt(3.0);
  for (int index = 0; index < static_cast<int>(seconds * kRate); ++index) {
    seed = seed * 1664525u + 1013904223u;
    push(audio, (static_cast<double>(seed) / 4294967295.0 * 2.0 - 1.0) * peak);
  }
  return audio;
}

fala::Audio hum(double seconds, double db) {
  fala::Audio audio;
  const double peak = amplitude(db) * std::sqrt(2.0);
  for (int index = 0; index < static_cast<int>(seconds * kRate); ++index) {
    push(audio, peak * std::sin(2.0 * M_PI * 120.0 * index / kRate));
  }
  return audio;
}

fala::Audio corpus(const char* name) {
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

// Soma b sobre a, com b atenuado em gain_db, no tamanho de a.
fala::Audio mix(const fala::Audio& a, const fala::Audio& b, double gain_db) {
  fala::Audio out;
  const double gain = std::pow(10.0, gain_db / 20.0);
  for (std::size_t at = 0; at + 1 < a.bytes.size(); at += 2) {
    const auto sa = static_cast<std::int16_t>(a.bytes[at] | (a.bytes[at + 1] << 8));
    double sb = 0;
    if (at + 1 < b.bytes.size()) {
      sb = static_cast<std::int16_t>(b.bytes[at] | (b.bytes[at + 1] << 8));
    }
    push(out, sa + sb * gain);
  }
  return out;
}

}  // namespace audio_test

void check_mic() {
  using namespace audio_test;
  fala::Audio empty;
  CHECK(fala::samples_silent(empty));
  fala::Audio zeros;
  zeros.bytes.assign(32000, 0);
  CHECK(fala::samples_silent(zeros));
  fala::Audio tiny;
  tiny.bytes = {0, 1};
  CHECK(fala::samples_silent(tiny));
  // Sala quieta e sala com ruído de fundo, sem voz: a tomada é descartada.
  CHECK(fala::samples_silent(noise(3, -65)));
  CHECK(fala::samples_silent(noise(3, -45)));
  // Ruído constante alto, como ventoinha: não é voz.
  CHECK(fala::samples_silent(hum(3, -38)));
  // Um estalo de 60 ms não é fala.
  auto click = noise(3, -65);
  const auto burst = noise(0.06, -12, 11);
  std::copy(burst.bytes.begin(), burst.bytes.end(), click.bytes.begin() + 32000);
  CHECK(fala::samples_silent(click));
  // A fala do corpus passa, sozinha e sobre ruído.
  const auto deploy = corpus("curto-deploy.wav");
  CHECK(!fala::samples_silent(deploy));
  CHECK(!fala::samples_silent(mix(noise(4, -60), deploy, 0)));
  // Fala fraca, 30 dB abaixo do corpus, sobre uma sala quieta, ainda passa.
  CHECK(!fala::samples_silent(mix(noise(4, -68), deploy, -30)));
  CHECK(fala::samples_silent(corpus("vazio.wav")));
  const auto level = fala::measure_level(mix(noise(4, -60), deploy, 0));
  CHECK(level.floor_db < -50);
  CHECK(level.peak_db > -20);
  CHECK(level.voiced_ms >= 1500);
  fala::DeviceMic mic;
  CHECK(mic.silent(empty));
  CHECK(!mic.silent(deploy));
}

void check_permissions() {
  const auto right = fala::right_option_key();
  CHECK(right.value != 0);
  const auto notch = fala::blockers_for(fala::Source::notch(), fala::Key{9}, right, false, true);
  CHECK(notch.count(fala::Blocker::microphone) == 1);
  CHECK(notch.count(fala::Blocker::accessibility) == 0);
  CHECK(notch.size() == 1);
  const auto ready = fala::blockers_for(fala::Source::from_key(right), right, right, true, true);
  CHECK(ready.empty());
  const auto listening = fala::blockers_for(fala::Source::from_key(right), right, right, true, false);
  CHECK(listening.count(fala::Blocker::accessibility) == 1);
  CHECK(listening.count(fala::Blocker::microphone) == 0);
  CHECK(listening.size() == 1);
  const auto changed = fala::blockers_for(fala::Source::from_key(fala::Key{9}), fala::Key{9}, right, true, true);
  CHECK(changed.empty());
  const auto changed_quiet =
      fala::blockers_for(fala::Source::from_key(fala::Key{9}), fala::Key{9}, right, false, true);
  CHECK(changed_quiet.count(fala::Blocker::microphone) == 1);
  CHECK(changed_quiet.size() == 1);
}

void check_models(const TempDir& temp) {
  auto named = fala::named_model(temp.path / "modelo");
  CHECK(named.weights.filename() == "gemma-4-E4B-it-Q4_0.gguf");
  CHECK(named.projector.filename() == "mmproj-gemma-4-E4B-it-BF16.gguf");
  CHECK(named.weights_bytes > named.projector_bytes);
  CHECK(named.weights_sha256.size() == 64);
  CHECK(named.projector_sha256.size() == 64);
  CHECK(named.weights_url.find("resolve/main") == std::string::npos);
  CHECK(named.weights_url.find("a69f018d7678a2b9f5e705f8903d6fb29b9b25dc") != std::string::npos);
  {
    std::filesystem::create_directories(named.weights.parent_path());
    std::ofstream(named.weights) << "x";
    std::ofstream(named.projector) << "y";
    fala::LocalModels models(named);
    CHECK(!models.ready());
  }
}

void check_pasteboard_and_field() {
  fala::NsPasteboard board("fala.teste.bandeja");
  board.replace(text_of("antes"));
  CHECK(board.string() == "antes");
  CHECK(board.borrow(text_of("durante")) == fala::BorrowOutcome::restored);
  CHECK(board.string() == "antes");
  board.on_paste([&] { board.replace(text_of("pessoa")); });
  CHECK(board.borrow(text_of("durante")) == fala::BorrowOutcome::person_copied);
  CHECK(board.string() == "pessoa");
  board.replace(text_of("copia"));
  CHECK(board.string() == "copia");

  fala::AxField field;
  CHECK(field.write_and_read_back(fala::FieldToken{1}, text_of("ola")) == fala::WriteOutcome::focus_moved);

  board.on_paste({});
  const std::vector<unsigned char> image = {1, 2, 3, 4, 5};
  const std::vector<unsigned char> file = {'f', 'i', 'l', 'e', ':', '/', '/', 'a'};
  board.set_data("public.png", image);
  CHECK(fala::front_stayed([&] { CHECK(board.borrow(text_of("durante")) == fala::BorrowOutcome::restored); }));
  CHECK(board.data("public.png") == image);
  board.set_data("public.file-url", file);
  CHECK(board.borrow(text_of("durante")) == fala::BorrowOutcome::restored);
  CHECK(board.data("public.file-url") == file);
}

void check_speech() {
  const auto with_mark = fala::transcript_of_output(
      "pensamento<channel|>Aviza o time que o deploy ficou para amanhã");
  CHECK(with_mark.kind == fala::TranscriptKind::words);
  CHECK(with_mark.words->value() == "Aviza o time que o deploy ficou para amanhã");
  const auto clean = fala::transcript_of_output("Mandar a nota do pull request para o financeiro hoje.");
  CHECK(clean.kind == fala::TranscriptKind::words);
  CHECK(clean.words->value() == "Mandar a nota do pull request para o financeiro hoje.");
  const auto quoted = fala::transcript_of_output("\"O deploy ficou para amanhã.\"\n");
  CHECK(quoted.kind == fala::TranscriptKind::words);
  CHECK(quoted.words->value() == "O deploy ficou para amanhã.");
  const auto curly = fala::transcript_of_output("“O deploy ficou para amanhã.”");
  CHECK(curly.words->value() == "O deploy ficou para amanhã.");
  const auto cited = fala::transcript_of_output("\"Sim\", ela disse, \"amanhã\"");
  CHECK(cited.words->value() == "\"Sim\", ela disse, \"amanhã\"");
  const auto only_quotes = fala::transcript_of_output("\"\"");
  CHECK(only_quotes.kind == fala::TranscriptKind::nothing);
  const auto marks = fala::transcript_of_output("<channel|><turn|>");
  CHECK(marks.kind == fala::TranscriptKind::marks_only);
  const auto empty = fala::transcript_of_output("");
  CHECK(empty.kind == fala::TranscriptKind::nothing);
  const auto blank_after = fala::transcript_of_output("<channel|>\n\n");
  CHECK(blank_after.kind == fala::TranscriptKind::nothing);

  std::ifstream deploy("proof/saida-e4b/curto-deploy.log");
  std::ifstream teto("proof/saida-e4b/teto.log");
  CHECK(static_cast<bool>(deploy));
  CHECK(static_cast<bool>(teto));
  std::string deploy_text((std::istreambuf_iterator<char>(deploy)), std::istreambuf_iterator<char>());
  std::string teto_text((std::istreambuf_iterator<char>(teto)), std::istreambuf_iterator<char>());
  const auto short_speech = fala::transcript_of_output(deploy_text);
  const auto long_speech = fala::transcript_of_output(teto_text);
  CHECK(short_speech.kind == fala::TranscriptKind::words);
  CHECK(long_speech.kind == fala::TranscriptKind::words);
  CHECK(short_speech.words->value().find('<') == std::string::npos);
  CHECK(long_speech.words->value().find('<') == std::string::npos);
  CHECK(short_speech.words->value().find("deploy") != std::string::npos);
  CHECK(long_speech.words->value().find("staging") != std::string::npos);
  CHECK(short_speech.words->value().find("thinking") == std::string::npos);
  CHECK(long_speech.words->value().find("thinking") == std::string::npos);

  std::ifstream source("src/ports/speech.cpp");
  std::string body((std::istreambuf_iterator<char>(source)), std::istreambuf_iterator<char>());
  CHECK(body.find("posix_spawn") == std::string::npos);
  CHECK(body.find("DYLD_INSERT") == std::string::npos);
  CHECK(body.find("system(") == std::string::npos);
  CHECK(body.find("fopen") == std::string::npos);
  CHECK(body.find("memory_audio") == std::string::npos);
}

void check_download_has_no_account() {
  std::ifstream source("src/ports/models.mm");
  std::string body((std::istreambuf_iterator<char>(source)), std::istreambuf_iterator<char>());
  CHECK(static_cast<bool>(source) || !body.empty());
  CHECK(body.find("std::system") == std::string::npos);
  CHECK(body.find("curl") == std::string::npos);
  CHECK(body.find("HF_TOKEN") == std::string::npos);
  CHECK(body.find("Bearer") == std::string::npos);
  CHECK(body.find("Authorization") != std::string::npos);
}

void check_mic_memory() {
  std::vector<unsigned char> kept;
  const unsigned char bytes[] = {0, 1, 2};
  fala::keep_captured(kept, bytes, 3);
  fala::keep_captured(kept, nullptr, 4);
  CHECK(kept.size() == 3);
  CHECK(kept[2] == 2);
  std::ifstream source("src/ports/mic.cpp");
  std::string body((std::istreambuf_iterator<char>(source)), std::istreambuf_iterator<char>());
  CHECK(body.find("ofstream") == std::string::npos);
  CHECK(body.find(".wav") == std::string::npos);
  CHECK(body.find("fopen") == std::string::npos);

  fala::SystemPermissions permissions(fala::right_option_key());
  const auto missing = permissions.missing(fala::Source::notch(), fala::right_option_key());
  if (missing.count(fala::Blocker::microphone) != 0) {
    return;
  }
  fala::DeviceMic mic;
  mic.start();
  std::this_thread::sleep_for(std::chrono::milliseconds(80));
  const auto audio = mic.stop();
  CHECK(mic.silent(audio) == fala::samples_silent(audio));
}

std::string read_ready(int fd) {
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

std::string cf_string(CFTypeRef value) {
  if (value == nullptr || CFGetTypeID(value) != CFStringGetTypeID()) {
    return {};
  }
  char buffer[256];
  if (!CFStringGetCString((CFStringRef)value, buffer, sizeof buffer, kCFStringEncodingUTF8)) {
    return {};
  }
  return buffer;
}

struct FieldSeen {
  std::string value;
  std::string selected;
  long location = -1;
  long length = -1;
};

FieldSeen read_focused_field() {
  FieldSeen seen;
  AXUIElementRef app = focused_app_copy();
  if (app == nullptr) {
    return seen;
  }
  AXUIElementRef focused = nullptr;
  AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute, (CFTypeRef*)&focused);
  CFRelease(app);
  if (focused == nullptr) {
    return seen;
  }
  CFTypeRef value = nullptr;
  if (AXUIElementCopyAttributeValue(focused, kAXValueAttribute, &value) == kAXErrorSuccess) {
    seen.value = cf_string(value);
    if (value != nullptr) {
      CFRelease(value);
    }
  }
  CFTypeRef selected = nullptr;
  if (AXUIElementCopyAttributeValue(focused, kAXSelectedTextAttribute, &selected) == kAXErrorSuccess) {
    seen.selected = cf_string(selected);
    if (selected != nullptr) {
      CFRelease(selected);
    }
  }
  CFTypeRef range_ref = nullptr;
  if (AXUIElementCopyAttributeValue(focused, kAXSelectedTextRangeAttribute, &range_ref) == kAXErrorSuccess &&
      range_ref != nullptr) {
    CFRange range{};
    if (AXValueGetValue((AXValueRef)range_ref, kAXValueTypeCFRange, &range)) {
      seen.location = range.location;
      seen.length = range.length;
    }
    CFRelease(range_ref);
  }
  CFRelease(focused);
  return seen;
}

struct FieldHost {
  pid_t pid = -1;
  int in = -1;
  int out = -1;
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

void check_inserts_at_cursor() {
  int in_pipe[2] = {-1, -1};
  int out_pipe[2] = {-1, -1};
  CHECK(pipe(in_pipe) == 0);
  CHECK(pipe(out_pipe) == 0);
  posix_spawn_file_actions_t actions;
  posix_spawn_file_actions_init(&actions);
  posix_spawn_file_actions_adddup2(&actions, in_pipe[0], STDIN_FILENO);
  posix_spawn_file_actions_adddup2(&actions, out_pipe[1], STDOUT_FILENO);
  posix_spawn_file_actions_addclose(&actions, in_pipe[1]);
  posix_spawn_file_actions_addclose(&actions, out_pipe[0]);
  pid_t pid = -1;
  char* argv[] = {const_cast<char*>("./tests/field_host"), nullptr};
  const int spawned = posix_spawn(&pid, "./tests/field_host", &actions, nullptr, argv, environ);
  posix_spawn_file_actions_destroy(&actions);
  close(in_pipe[0]);
  close(out_pipe[1]);
  FieldHost host{pid, in_pipe[1], out_pipe[0]};
  CHECK(spawned == 0);
  CHECK(read_ready(host.out).rfind("READY", 0) == 0);

  auto once = [&](const char* mode, const char* value, const char* selected, long location, long length) {
    if (mode != nullptr) {
      const std::string line = std::string(mode) + "\n";
      CHECK(write(host.in, line.data(), line.size()) == static_cast<ssize_t>(line.size()));
      CHECK(read_ready(host.out).rfind("READY", 0) == 0);
    }
    bool focused = false;
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(5);
    while (std::chrono::steady_clock::now() < deadline) {
      activate_process(static_cast<int>(host.pid));
      if (front_is(host.pid)) {
        focused = true;
        break;
      }
      std::this_thread::sleep_for(std::chrono::milliseconds(80));
    }
    CHECK(focused);
    if (!focused) {
      return;
    }
    fala::AxField field;
    const auto capture = field.capture();
    const auto* aim = std::get_if<fala::Aim>(&capture);
    const auto* aimed = aim == nullptr ? nullptr : std::get_if<fala::AimField>(aim);
    CHECK(aimed != nullptr && aimed->read_back == fala::ReadBack::possible);
    if (aimed == nullptr) {
      return;
    }
    CHECK(field.write_and_read_back(aimed->token, text_of("XY")) == fala::WriteOutcome::confirmed);
    const auto seen = read_focused_field();
    CHECK(seen.value == value);
    CHECK(seen.selected == selected);
    CHECK(seen.location == location);
    CHECK(seen.length == length);
  };

  once(nullptr, "abcXYdef", "", 5, 0);
  once("selection", "abXYcdef", "cd", 4, 2);
}

void check_speech_returns_while_the_process_runs() {
  fala::MtmdSpeech speech{"/nonexistent/weights.gguf", "/nonexistent/projector.gguf"};
  std::atomic<int> calls{0};
  const auto start = std::chrono::steady_clock::now();
  speech.transcribe(fala::Audio{std::vector<unsigned char>(32, 1)}, fala::Cancel{7},
                    [&](fala::TakeId, fala::Transcript) { calls.fetch_add(1); });
  CHECK(std::chrono::steady_clock::now() - start < std::chrono::seconds(2));
  CHECK(calls.load() == 0);
  speech.abandon({});
  const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(2);
  while (std::chrono::steady_clock::now() < deadline) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
  }
  CHECK(calls.load() == 0);
}

}  // namespace

int main() {
  try {
    TempDir temp;
    check_disk(temp);
    check_mic();
    check_permissions();
    check_models(temp);
    check_pasteboard_and_field();
    check_speech();
    check_speech_returns_while_the_process_runs();
    check_download_has_no_account();
    check_mic_memory();
    check_inserts_at_cursor();
  } catch (const std::exception& error) {
    std::cerr << "FAIL " << error.what() << "\n";
    return 1;
  }
  if (g_fails != 0) {
    std::cerr << g_fails << " checks failed\n";
    return 1;
  }
  std::cout << "ports ok. disk, silence, permissions, model files, pasteboard. write inserts at the cursor.\n";
  return 0;
}
