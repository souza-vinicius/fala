#include "ports/speech.hpp"

#include "ports/models.hpp"

#include "ggml-backend.h"
#include "whisper.h"

#include <dispatch/dispatch.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cmath>
#include <cstdlib>
#include <memory>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <deque>
#include <exception>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <utility>
#include <vector>

extern "C" void fala_log_line(const char* line);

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

// Junta segmentos de ditado sem remover aspas nem palavras da fala.
std::string join_segment(std::string text, const char* segment) {
  auto next = trimmed(segment == nullptr ? "" : segment);
  if (next.empty()) return text;
  if (!text.empty()) text += ' ';
  text += next;
  return text;
}

void log_line(const std::string& line) {
  std::fprintf(stderr, "%s\n", line.c_str());
  fala_log_line(line.c_str());
}

std::vector<float> pcm_f32(const std::vector<unsigned char>& bytes) {
  std::vector<float> samples(bytes.size() / 2);
  for (std::size_t i = 0; i < samples.size(); ++i) {
    const auto low = static_cast<unsigned>(bytes[i * 2]);
    const auto high = static_cast<unsigned>(bytes[i * 2 + 1]);
    samples[i] = static_cast<float>(static_cast<std::int16_t>(low | (high << 8))) / 32768.0f;
  }
  return samples;
}

struct Finish {
  std::shared_ptr<std::atomic<bool>> alive;
  std::shared_ptr<std::atomic<std::uint64_t>> epoch;
  std::uint64_t job_epoch = 0;
  std::function<void(TakeId, Transcript)> done;
  TakeId id = 0;
  Transcript transcript;
};

void finish_on_main(void* context) {
  std::unique_ptr<Finish> finish(static_cast<Finish*>(context));
  try {
    if (!finish->alive->load() || finish->epoch->load() != finish->job_epoch) {
      return;
    }
    finish->done(finish->id, std::move(finish->transcript));
  } catch (const std::exception& error) {
    log_line(std::string("Fala! callback: ") + error.what());
  } catch (...) {
    log_line("Fala! callback: erro inesperado");
  }
}

struct ExitTarget {
  void (*release)(void*) = nullptr;
  void* self = nullptr;
};

std::mutex& exit_mu() {
  static std::mutex mu;
  return mu;
}

ExitTarget& exit_target() {
  static ExitTarget target;
  return target;
}

void release_on_exit() {
  void (*release)(void*) = nullptr;
  void* self = nullptr;
  {
    std::lock_guard lock(exit_mu());
    release = exit_target().release;
    self = exit_target().self;
    exit_target() = {};
  }
  if (release == nullptr || self == nullptr) {
    return;
  }
  try {
    release(self);
  } catch (...) {
  }
}

void arm_exit_hook() {
  static std::once_flag once;
  std::call_once(once, [] { std::atexit(release_on_exit); });
}

void set_exit_target(void (*release)(void*), void* self) {
  std::lock_guard lock(exit_mu());
  exit_target().release = release;
  exit_target().self = self;
}

void clear_exit_target(void* self) {
  std::lock_guard lock(exit_mu());
  if (exit_target().self == self) {
    exit_target() = {};
  }
}

std::atomic<void*>& exit_impl_slot() {
  static std::atomic<void*> slot{nullptr};
  return slot;
}

void clear_exit_impl(void* self) {
  void* expected = self;
  exit_impl_slot().compare_exchange_strong(expected, nullptr);
}

}  // namespace

struct WhisperSpeech::Impl {
  struct Job {
    std::uint64_t epoch = 0;
    Audio audio;
    TakeId id = 0;
    std::function<void(TakeId, Transcript)> done;
  };

  std::filesystem::path weights;
  std::string weights_sha256;
  std::atomic<bool> refused{false};
  std::shared_ptr<std::atomic<bool>> alive = std::make_shared<std::atomic<bool>>(true);
  std::shared_ptr<std::atomic<std::uint64_t>> epoch = std::make_shared<std::atomic<std::uint64_t>>(1);
  std::atomic<bool> abort_infer{false};
  std::atomic<bool> stop{false};
  std::atomic<bool> shut{false};
  std::atomic<int> loads{0};
  std::atomic<double> load_seconds{0};
  std::atomic<bool> warm{false};

  std::mutex queue_mu;
  std::condition_variable queue_cv;
  std::deque<Job> jobs;
  std::thread worker;
  std::mutex raw_mu;
  std::string raw;

  whisper_context* context = nullptr;

  static void release_self(void* self) { static_cast<Impl*>(self)->shutdown(); }
  Impl(std::filesystem::path path, std::string sha256) : weights(std::move(path)), weights_sha256(std::move(sha256)) {
    (void)exit_impl_slot();
    // Cria os estáticos do ggml antes do hook de saída. O exit() desfaz na ordem inversa, então o hook
    // espera a carga terminar antes de o Metal ser destruído.
    whisper_log_set([](enum ggml_log_level, const char*, void*) {}, nullptr);
    (void)ggml_backend_dev_count();
    set_exit_target(&Impl::release_self, this);
    arm_exit_hook();
  }

  void shutdown() {
    clear_exit_target(this);
    clear_exit_impl(this);
    if (shut.exchange(true)) return;
    alive->store(false);
    stop.store(true);
    abort_infer.store(true);
    epoch->fetch_add(1);
    {
      std::lock_guard lock(queue_mu);
      jobs.clear();
    }
    queue_cv.notify_all();
    if (worker.joinable()) worker.join();
    clear_exit_impl(this);
    if (context) whisper_free(std::exchange(context, nullptr));
  }

  static bool should_abort(void* user) {
    const auto* self = static_cast<const Impl*>(user);
    return self->stop.load() || self->abort_infer.load();
  }

  bool current(std::uint64_t job_epoch) const {
    return !stop.load() && epoch->load() == job_epoch && !abort_infer.load();
  }

  void load() {
    if (loads.load() != 0 || stop.load() || refused.load()) return;
    std::error_code error;
    if (!std::filesystem::is_regular_file(weights, error)) return;
    const auto started = std::chrono::steady_clock::now();
    // Abre o arquivo uma vez. O SHA-256 é conferido nesse descritor, e a biblioteca lê do mesmo
    // descritor. Trocar o arquivo no caminho depois da conferência não muda o que é carregado.
    struct CloseFile {
      void operator()(std::FILE* open) const { std::fclose(open); }
    };
    std::unique_ptr<std::FILE, CloseFile> file(std::fopen(weights.c_str(), "rb"));
    if (!file) return;
    const auto digest = sha256_open(file.get(), [this] { return stop.load(); });
    if (stop.load()) return;
    if (!same_hash(digest, weights_sha256)) {
      // O parser do modelo não vê um arquivo diferente da revisão fixada.
      refused.store(true);
      log_line("Fala! modelo recusado: o SHA-256 não bate com a revisão fixada");
      return;
    }
    std::rewind(file.get());
    // Não encaminha mensagens da biblioteca: áudio e texto não entram nos logs.
    whisper_log_set([](enum ggml_log_level, const char*, void*) {}, nullptr);
    auto params = whisper_context_default_params();
    params.use_gpu = true;
    whisper_model_loader loader{};
    loader.context = file.get();
    loader.read = [](void* ctx, void* output, std::size_t size) {
      return std::fread(output, 1, size, static_cast<std::FILE*>(ctx));
    };
    loader.eof = [](void* ctx) { return std::feof(static_cast<std::FILE*>(ctx)) != 0; };
    // O arquivo é fechado aqui, pelo unique_ptr, em qualquer caminho.
    loader.close = [](void*) {};
    context = whisper_init_with_params(&loader, params);
    if (!context) return;
    // Registra depois de inicializar o backend, para liberar o contexto antes dos estáticos do ggml.
    struct ExitRelease {
      ~ExitRelease() {
        auto* impl = static_cast<Impl*>(exit_impl_slot().exchange(nullptr));
        if (impl) impl->shutdown();
      }
    };
    static ExitRelease release;
    exit_impl_slot().store(this);
    load_seconds.store(std::chrono::duration<double>(std::chrono::steady_clock::now() - started).count());
    loads.store(1);
    log_line("Fala! modelo Whisper carregado");
  }

  void deliver(Job& job, Transcript transcript) {
    if (!current(job.epoch)) {
      return;
    }
    auto* finish = new Finish{alive, epoch, job.epoch, std::move(job.done), job.id, std::move(transcript)};
    dispatch_async_f(dispatch_get_main_queue(), finish, finish_on_main);
  }

  void deliver_failed(Job& job) {
    Transcript transcript;
    transcript.kind = TranscriptKind::failed;
    deliver(job, std::move(transcript));
  }

  void handle(Job job) {
    if (stop.load() || epoch->load() != job.epoch) return;
    abort_infer.store(false);
    if (!current(job.epoch)) return;
    try {
      const auto samples = pcm_f32(job.audio.bytes);
      if (samples.empty()) {
        deliver(job, {TranscriptKind::nothing, std::nullopt});
        return;
      }
      if (loads.load() == 0) load();
      if (!current(job.epoch)) return;
      if (!context) {
        deliver_failed(job);
        return;
      }
      auto params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
      params.language = "pt";
      params.translate = false;
      params.no_context = true;
      params.no_timestamps = true;
      params.print_special = false;
      params.print_progress = false;
      params.print_realtime = false;
      params.print_timestamps = false;
      params.abort_callback = should_abort;
      params.abort_callback_user_data = this;
      const auto status = whisper_full(context, params, samples.data(), static_cast<int>(samples.size()));
      if (!current(job.epoch)) return;
      if (status != 0) {
        deliver_failed(job);
        return;
      }
      std::string text;
      for (int i = 0; i < whisper_full_n_segments(context); ++i) {
        text = join_segment(std::move(text), whisper_full_get_segment_text(context, i));
      }
      {
        std::lock_guard lock(raw_mu);
        raw = text;
      }
      deliver(job, transcript_of_output(text));
    } catch (...) {
      log_line("Fala! falha ao transcrever");
      deliver_failed(job);
    }
  }

  void run() {
    try {
      load();
      while (!stop.load()) {
        Job job;
        bool have_job = false;
        bool warm_load = false;
        {
          std::unique_lock lock(queue_mu);
          queue_cv.wait(lock, [&] { return stop.load() || !jobs.empty() || warm.load(); });
          if (stop.load()) {
            break;
          }
          warm_load = warm.exchange(false);
          if (!jobs.empty()) {
            job = std::move(jobs.front());
            jobs.pop_front();
            have_job = true;
          }
        }
        if (warm_load) {
          load();
        }
        if (!have_job) {
          continue;
        }
        try {
          handle(std::move(job));
        } catch (const std::exception& error) {
          log_line(std::string("Fala! fila: ") + error.what());
        } catch (...) {
          log_line("Fala! fila: erro inesperado");
        }
      }
    } catch (const std::exception& error) {
      log_line(std::string("Fala! carga: ") + error.what());
    } catch (...) {
      log_line("Fala! carga: erro inesperado");
    }
  }
};

Transcript transcript_of_output(const std::string& output) {
  Transcript transcript;
  const auto text = trimmed(output);
  if (text.empty()) {
    transcript.kind = TranscriptKind::nothing;
    return transcript;
  }
  auto plain = accept_plain(text);
  if (!plain) {
    transcript.kind = TranscriptKind::marks_only;
    return transcript;
  }
  transcript.kind = TranscriptKind::words;
  transcript.words = std::move(*plain);
  return transcript;
}

WhisperSpeech::WhisperSpeech(std::filesystem::path weights, std::string sha256)
    : impl_(std::make_unique<Impl>(std::move(weights), std::move(sha256))) {
  impl_->worker = std::thread([impl = impl_.get()] {
    try {
      impl->run();
    } catch (const std::exception& error) {
      log_line(std::string("Fala! thread: ") + error.what());
    } catch (...) {
      log_line("Fala! thread: erro inesperado");
    }
  });
}

void WhisperSpeech::shutdown() {
  if (impl_) {
    impl_->shutdown();
  }
}

WhisperSpeech::~WhisperSpeech() { shutdown(); }

void WhisperSpeech::abandon(Cancel) {
  impl_->abort_infer.store(true);
  impl_->epoch->fetch_add(1);
}

void WhisperSpeech::preload() {
  {
    std::lock_guard<std::mutex> lock(impl_->queue_mu);
    impl_->warm.store(true);
  }
  impl_->queue_cv.notify_one();
}

void WhisperSpeech::transcribe(Audio audio, Cancel cancel, std::function<void(TakeId, Transcript)> done) {
  Impl::Job job;
  job.epoch = impl_->epoch->load();
  job.audio = std::move(audio);
  job.id = cancel.value;
  job.done = std::move(done);
  {
    std::lock_guard<std::mutex> lock(impl_->queue_mu);
    impl_->jobs.push_back(std::move(job));
  }
  impl_->queue_cv.notify_one();
}

int WhisperSpeech::loads() const { return impl_->loads.load(); }

bool WhisperSpeech::refused() const { return impl_->refused.load(); }

double WhisperSpeech::load_seconds() const { return impl_->load_seconds.load(); }

std::string WhisperSpeech::last_raw() const {
  std::lock_guard<std::mutex> lock(impl_->raw_mu);
  return impl_->raw;
}

}  // namespace fala
