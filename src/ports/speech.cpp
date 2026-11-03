#include "ports/speech.hpp"

#include "fala/seams.hpp"

#include <cctype>
#include <chrono>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

#include <mach-o/dyld.h>

#include <atomic>
#include <cerrno>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <dispatch/dispatch.h>
#include <functional>
#include <memory>
#include <string>
#include <thread>
#include <vector>

extern char** environ;

namespace fala {
namespace {

std::string trimmed(std::string text) {
  while (!text.empty() && std::isspace(static_cast<unsigned char>(text.front()))) {
    text.erase(text.begin());
  }
  while (!text.empty() && std::isspace(static_cast<unsigned char>(text.back()))) {
    text.pop_back();
  }
  return text;
}

bool time_footer(const std::string& line) {
  std::size_t index = 0;
  while (index < line.size() && std::isspace(static_cast<unsigned char>(line[index]))) {
    ++index;
  }
  if (index >= line.size() || !std::isdigit(static_cast<unsigned char>(line[index]))) {
    return false;
  }
  return line.find(" real") != std::string::npos;
}

std::string speech_after(const std::string& output) {
  const std::string mark = "<channel|>";
  const auto pos = output.rfind(mark);
  if (pos == std::string::npos) {
    return {};
  }
  std::string rest = output.substr(pos + mark.size());
  std::string kept;
  std::size_t start = 0;
  while (start <= rest.size()) {
    const auto end = rest.find('\n', start);
    const auto line = rest.substr(start, end == std::string::npos ? std::string::npos : end - start);
    if (time_footer(line)) {
      break;
    }
    if (!kept.empty()) {
      kept.push_back('\n');
    }
    kept += line;
    if (end == std::string::npos) {
      break;
    }
    start = end + 1;
  }
  return trimmed(kept);
}

}  // namespace

Transcript transcript_of_output(const std::string& output) {
  Transcript transcript;
  if (output.find("<channel|>") == std::string::npos) {
    transcript.kind = TranscriptKind::failed;
    return transcript;
  }
  const auto speech = speech_after(output);
  if (speech.empty()) {
    transcript.kind = TranscriptKind::nothing;
    return transcript;
  }
  auto plain = accept_plain(speech);
  if (!plain) {
    transcript.kind = TranscriptKind::marks_only;
    return transcript;
  }
  transcript.kind = TranscriptKind::words;
  transcript.words = std::move(*plain);
  return transcript;
}

void append_u16(std::vector<unsigned char>& out, std::uint16_t value) {
  out.push_back(static_cast<unsigned char>(value & 0xff));
  out.push_back(static_cast<unsigned char>((value >> 8) & 0xff));
}

void append_u32(std::vector<unsigned char>& out, std::uint32_t value) {
  out.push_back(static_cast<unsigned char>(value & 0xff));
  out.push_back(static_cast<unsigned char>((value >> 8) & 0xff));
  out.push_back(static_cast<unsigned char>((value >> 16) & 0xff));
  out.push_back(static_cast<unsigned char>((value >> 24) & 0xff));
}

std::vector<unsigned char> wav_from_pcm(const std::vector<unsigned char>& pcm) {
  const std::uint32_t rate = 16000;
  const std::uint16_t channels = 1;
  const std::uint16_t bits = 16;
  const std::uint32_t data_bytes = static_cast<std::uint32_t>(pcm.size());
  std::vector<unsigned char> out;
  out.reserve(44 + pcm.size());
  out.insert(out.end(), {'R', 'I', 'F', 'F'});
  append_u32(out, 36 + data_bytes);
  out.insert(out.end(), {'W', 'A', 'V', 'E', 'f', 'm', 't', ' '});
  append_u32(out, 16);
  append_u16(out, 1);
  append_u16(out, channels);
  append_u32(out, rate);
  append_u32(out, rate * channels * bits / 8);
  append_u16(out, channels * bits / 8);
  append_u16(out, bits);
  out.insert(out.end(), {'d', 'a', 't', 'a'});
  append_u32(out, data_bytes);
  out.insert(out.end(), pcm.begin(), pcm.end());
  return out;
}

std::string memory_audio_library() {
  char raw[4096];
  uint32_t size = sizeof raw;
  if (_NSGetExecutablePath(raw, &size) != 0) {
    return {};
  }
  const auto beside = std::filesystem::path(raw).parent_path() / "libfala_memory_audio.dylib";
  if (!std::filesystem::exists(beside)) {
    return {};
  }
  return beside.string();
}

std::string read_fd(int fd) {
  std::string out;
  char buffer[4096];
  while (true) {
    const ssize_t step = read(fd, buffer, sizeof buffer);
    if (step < 0) {
      if (errno == EINTR) {
        continue;
      }
      if (errno == EAGAIN) {
        break;
      }
      break;
    }
    if (step == 0) {
      break;
    }
    out.append(buffer, buffer + step);
  }
  return out;
}

struct Finish {
  std::shared_ptr<std::atomic<bool>> alive;
  std::function<void(TakeId, Transcript)> done;
  TakeId id = 0;
  Transcript transcript;
};

void finish_on_main(void* context) {
  std::unique_ptr<Finish> finish(static_cast<Finish*>(context));
  if (!finish->alive->load()) {
    return;
  }
  try {
    finish->done(finish->id, std::move(finish->transcript));
  } catch (const OpenSeam&) {
  }
}

void deliver(const std::shared_ptr<std::atomic<bool>>& alive, std::function<void(TakeId, Transcript)> done,
             TakeId id, Transcript transcript) {
  auto* finish = new Finish{alive, std::move(done), id, std::move(transcript)};
  dispatch_async_f(dispatch_get_main_queue(), finish, finish_on_main);
}

MtmdSpeech::MtmdSpeech(std::filesystem::path binary, std::filesystem::path weights,
                      std::filesystem::path projector)
    : binary_(std::move(binary)),
      weights_(std::move(weights)),
      projector_(std::move(projector)),
      alive_(std::make_shared<std::atomic<bool>>(true)) {}

MtmdSpeech::~MtmdSpeech() {
  alive_->store(false);
  abandon({});
}

void MtmdSpeech::abandon(Cancel) {
  const int child = child_->exchange(-1);
  if (child > 0) {
    kill(child, SIGTERM);
  }
}

void MtmdSpeech::transcribe(Audio audio, Cancel cancel, std::function<void(TakeId, Transcript)> done) {
  auto fail = [&] {
    Transcript transcript;
    transcript.kind = TranscriptKind::failed;
    done(cancel.value, std::move(transcript));
  };
  const auto library = memory_audio_library();
  if (library.empty()) {
    fail();
    return;
  }
  const auto wav = wav_from_pcm(audio.bytes);
  int audio_pipe[2] = {-1, -1};
  int out_pipe[2] = {-1, -1};
  int err_pipe[2] = {-1, -1};
  if (pipe(audio_pipe) != 0 || pipe(out_pipe) != 0 || pipe(err_pipe) != 0) {
    if (audio_pipe[0] >= 0) {
      close(audio_pipe[0]);
      close(audio_pipe[1]);
    }
    if (out_pipe[0] >= 0) {
      close(out_pipe[0]);
      close(out_pipe[1]);
    }
    fail();
    return;
  }
  posix_spawn_file_actions_t actions;
  posix_spawn_file_actions_init(&actions);
  posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
  posix_spawn_file_actions_adddup2(&actions, audio_pipe[0], 3);
  posix_spawn_file_actions_addclose(&actions, audio_pipe[1]);
  if (audio_pipe[0] != 3) {
    posix_spawn_file_actions_addclose(&actions, audio_pipe[0]);
  }
  posix_spawn_file_actions_adddup2(&actions, out_pipe[1], STDOUT_FILENO);
  posix_spawn_file_actions_adddup2(&actions, err_pipe[1], STDERR_FILENO);
  const std::string binary = binary_.string();
  const std::string weights = weights_.string();
  const std::string projector = projector_.string();
  const std::string prompt =
      "Transcribe the following speech segment in Brazilian Portuguese into Brazilian Portuguese text.";
  const std::string inserted = "DYLD_INSERT_LIBRARIES=" + library;
  std::vector<char*> envp;
  for (char** item = environ; *item != nullptr; ++item) {
    if (std::strncmp(*item, "DYLD_INSERT_LIBRARIES=", 22) == 0 ||
        std::strncmp(*item, "FALA_AUDIO_FD=", 14) == 0) {
      continue;
    }
    envp.push_back(*item);
  }
  envp.push_back(const_cast<char*>("FALA_AUDIO_FD=3"));
  envp.push_back(const_cast<char*>(inserted.c_str()));
  envp.push_back(nullptr);
  char* argv[] = {
      const_cast<char*>(binary.c_str()),
      const_cast<char*>("-m"),
      const_cast<char*>(weights.c_str()),
      const_cast<char*>("--mmproj"),
      const_cast<char*>(projector.c_str()),
      const_cast<char*>("--audio"),
      const_cast<char*>("fala-memory-audio"),
      const_cast<char*>("-p"),
      const_cast<char*>(prompt.c_str()),
      const_cast<char*>("--jinja"),
      const_cast<char*>("--temp"),
      const_cast<char*>("0"),
      const_cast<char*>("-c"),
      const_cast<char*>("8192"),
      const_cast<char*>("-n"),
      const_cast<char*>("2048"),
      nullptr,
  };
  pid_t pid = -1;
  const int spawned = posix_spawn(&pid, binary.c_str(), &actions, nullptr, argv, envp.data());
  posix_spawn_file_actions_destroy(&actions);
  close(audio_pipe[0]);
  close(out_pipe[1]);
  close(err_pipe[1]);
  if (spawned != 0 || pid <= 0) {
    close(audio_pipe[1]);
    close(out_pipe[0]);
    close(err_pipe[0]);
    fail();
    return;
  }
  std::size_t wrote = 0;
  while (wrote < wav.size()) {
    const ssize_t n = write(audio_pipe[1], wav.data() + wrote, wav.size() - wrote);
    if (n < 0) {
      if (errno == EINTR) {
        continue;
      }
      close(audio_pipe[1]);
      kill(pid, SIGKILL);
      int status = 0;
      waitpid(pid, &status, 0);
      close(out_pipe[0]);
      close(err_pipe[0]);
      fail();
      return;
    }
    wrote += static_cast<std::size_t>(n);
  }
  close(audio_pipe[1]);
  child_->store(pid);
  fcntl(out_pipe[0], F_SETFL, O_NONBLOCK);
  fcntl(err_pipe[0], F_SETFL, O_NONBLOCK);
  const int out_fd = out_pipe[0];
  const int err_fd = err_pipe[0];
  auto alive = alive_;
  auto child = child_;
  std::thread([alive, child, done = std::move(done), pid, out_fd, err_fd, cancel]() mutable {
    std::string output;
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(180);
    int status = 0;
    bool reaped = false;
    while (!reaped) {
      pollfd slots[2] = {{out_fd, POLLIN, 0}, {err_fd, POLLIN, 0}};
      poll(slots, 2, 100);
      output += read_fd(out_fd);
      output += read_fd(err_fd);
      const pid_t got = waitpid(pid, &status, WNOHANG);
      if (got == pid) {
        reaped = true;
      } else if (std::chrono::steady_clock::now() > deadline) {
        kill(pid, SIGKILL);
        waitpid(pid, &status, 0);
        reaped = true;
      }
    }
    output += read_fd(out_fd);
    output += read_fd(err_fd);
    close(out_fd);
    close(err_fd);
    int current = static_cast<int>(pid);
    child->compare_exchange_strong(current, -1);
    Transcript transcript;
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
      transcript.kind = TranscriptKind::failed;
    } else {
      transcript = transcript_of_output(output);
    }
    deliver(alive, std::move(done), cancel.value, std::move(transcript));
  }).detach();
}

}  // namespace fala
