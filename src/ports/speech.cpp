#include "ports/speech.hpp"

#include "chat.h"
#include "common.h"
#include "llama.h"
#include "mtmd-helper.h"
#include "mtmd.h"
#include "sampling.h"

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

constexpr int kContext = 8192;
constexpr int kPredict = 2048;
constexpr int kBatch = 2048;
constexpr int kUbatch = 512;
constexpr int kPcmRate = 16000;
constexpr const char* kPrompt =
    "Transcribe the following speech segment in Brazilian Portuguese into Brazilian Portuguese text.";

std::string trimmed(std::string text) {
  while (!text.empty() && std::isspace(static_cast<unsigned char>(text.front()))) {
    text.erase(text.begin());
  }
  while (!text.empty() && std::isspace(static_cast<unsigned char>(text.back()))) {
    text.pop_back();
  }
  return text;
}

// Na tomada real o modelo devolveu a frase inteira entre aspas. As aspas são do modelo, não da fala.
// Só sai um par que embrulha o texto todo e não aparece no meio dele.
std::string unquoted(std::string text) {
  static const std::pair<std::string, std::string> pairs[] = {
      {"\"", "\""}, {"“", "”"}, {"«", "»"}, {"'", "'"}, {"‘", "’"}};
  for (const auto& [open, close] : pairs) {
    if (text.size() < open.size() + close.size() || text.compare(0, open.size(), open) != 0 ||
        text.compare(text.size() - close.size(), close.size(), close) != 0) {
      continue;
    }
    std::string inner = text.substr(open.size(), text.size() - open.size() - close.size());
    if (inner.find(open) != std::string::npos || inner.find(close) != std::string::npos) {
      return text;
    }
    return trimmed(std::move(inner));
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

std::string without_footer(const std::string& text) {
  std::string kept;
  std::size_t start = 0;
  while (start <= text.size()) {
    const auto end = text.find('\n', start);
    const auto line = text.substr(start, end == std::string::npos ? std::string::npos : end - start);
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
  return kept;
}

std::string speech_body(const std::string& output) {
  const std::string mark = "<channel|>";
  const auto pos = output.rfind(mark);
  if (pos == std::string::npos) {
    return without_footer(output);
  }
  return without_footer(output.substr(pos + mark.size()));
}

std::string strip_controls(const std::string& text, bool* saw_mark) {
  std::string kept;
  for (std::size_t index = 0; index < text.size();) {
    if (text[index] == '<') {
      const auto end = text.find('>', index + 1);
      const auto newline = text.find('\n', index + 1);
      if (end != std::string::npos && (newline == std::string::npos || end < newline)) {
        if (saw_mark != nullptr) {
          *saw_mark = true;
        }
        index = end + 1;
        continue;
      }
    }
    kept.push_back(text[index]);
    ++index;
  }
  return kept;
}

void log_line(const std::string& line) {
  std::fprintf(stderr, "%s\n", line.c_str());
  fala_log_line(line.c_str());
}

std::vector<float> pcm_f32(const std::vector<unsigned char>& bytes, int from_rate, int to_rate) {
  if (bytes.size() < 2 || from_rate <= 0) {
    return {};
  }
  const std::size_t count = bytes.size() / 2;
  std::vector<float> source(count);
  for (std::size_t index = 0; index < count; ++index) {
    const auto low = static_cast<unsigned>(bytes[index * 2]);
    const auto high = static_cast<unsigned>(bytes[index * 2 + 1]);
    const auto sample = static_cast<std::int16_t>(low | (high << 8));
    source[index] = static_cast<float>(sample) / 32768.0f;
  }
  if (to_rate <= 0 || to_rate == from_rate) {
    return source;
  }
  const double ratio = static_cast<double>(to_rate) / static_cast<double>(from_rate);
  const auto out_count = static_cast<std::size_t>(std::llround(static_cast<double>(count) * ratio));
  if (out_count == 0) {
    return {};
  }
  std::vector<float> out(out_count);
  for (std::size_t index = 0; index < out_count; ++index) {
    const double position = static_cast<double>(index) / ratio;
    const auto left = static_cast<std::size_t>(position);
    const auto right = std::min(left + 1, count - 1);
    const float mix = static_cast<float>(position - static_cast<double>(left));
    out[index] = source[left] * (1.0f - mix) + source[right] * mix;
  }
  return out;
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

struct MtmdSpeech::Impl {
  struct Job {
    std::uint64_t epoch = 0;
    Audio audio;
    TakeId id = 0;
    std::function<void(TakeId, Transcript)> done;
  };

  std::filesystem::path weights;
  std::filesystem::path projector;
  std::shared_ptr<std::atomic<bool>> alive = std::make_shared<std::atomic<bool>>(true);
  std::shared_ptr<std::atomic<std::uint64_t>> epoch = std::make_shared<std::atomic<std::uint64_t>>(1);
  std::atomic<bool> abort_infer{false};
  std::atomic<bool> stop{false};
  std::atomic<bool> shut{false};
  std::atomic<bool> backend_ready{false};
  std::atomic<int> loads{0};
  std::atomic<double> load_seconds{0};
  // O template do GGUF aceita enable_thinking. Desligado: contra o texto falado, o erro é parecido e o tempo cai.
  std::atomic<bool> thinking{false};
  std::atomic<bool> warm{false};

  std::mutex queue_mu;
  std::condition_variable queue_cv;
  std::deque<Job> jobs;
  std::thread worker;
  std::mutex raw_mu;
  std::string raw;

  llama_model* model = nullptr;
  llama_context* context = nullptr;
  mtmd_context* vision = nullptr;
  common_chat_templates_ptr templates;
  common_sampler* sampler = nullptr;
  std::optional<common_batch> batch;
  const llama_vocab* vocab = nullptr;
  int sample_rate = kPcmRate;
  int threads = 4;
  llama_pos past = 0;

  static void release_self(void* self) { static_cast<Impl*>(self)->shutdown(); }

  void prepare_backend() {
    std::error_code missing;
    if (!std::filesystem::is_regular_file(weights, missing) ||
        !std::filesystem::is_regular_file(projector, missing)) {
      return;
    }
    static std::once_flag once;
    std::call_once(once, [] {
      llama_backend_init();
      common_init();
    });
    backend_ready.store(true);
    arm_exit_hook();
  }

  explicit Impl(std::filesystem::path weights_in, std::filesystem::path projector_in)
      : weights(std::move(weights_in)), projector(std::move(projector_in)) {
    (void)exit_impl_slot();
    set_exit_target(&Impl::release_self, this);
    prepare_backend();
  }

  void shutdown() {
    clear_exit_target(this);
    clear_exit_impl(this);
    if (shut.exchange(true)) {
      return;
    }
    alive->store(false);
    stop.store(true);
    abort_infer.store(true);
    epoch->fetch_add(1);
    queue_cv.notify_all();
    if (worker.joinable()) {
      worker.join();
    }
    // A carga publica o ponteiro no fim e pode ter passado do clear acima.
    clear_exit_impl(this);
    release_model();
    if (backend_ready.exchange(false)) {
      llama_backend_free();
    }
  }

  static bool should_abort(void* user) {
    const auto* self = static_cast<const Impl*>(user);
    return self->stop.load() || self->abort_infer.load();
  }

  static bool keep_loading(float, void* user) {
    const auto* self = static_cast<const Impl*>(user);
    return !self->stop.load();
  }

  bool current(std::uint64_t job_epoch) const {
    return !stop.load() && epoch->load() == job_epoch && !abort_infer.load();
  }

  void release_model() {
    if (sampler != nullptr) {
      common_sampler_free(sampler);
      sampler = nullptr;
    }
    templates.reset();
    if (vision != nullptr) {
      mtmd_free(vision);
      vision = nullptr;
    }
    batch.reset();
    if (context != nullptr) {
      llama_free(context);
      context = nullptr;
    }
    if (model != nullptr) {
      llama_model_free(model);
      model = nullptr;
    }
    vocab = nullptr;
  }

  void load() {
    if (loads.load() != 0 || stop.load()) {
      return;
    }
    std::error_code missing;
    if (!std::filesystem::is_regular_file(weights, missing) ||
        !std::filesystem::is_regular_file(projector, missing)) {
      return;
    }
    prepare_backend();
    if (stop.load()) {
      return;
    }
    const auto started = std::chrono::steady_clock::now();
    common_params params;
    params.model.path = weights.string();
    params.mmproj.path = projector.string();
    params.n_ctx = kContext;
    params.n_batch = kBatch;
    params.n_ubatch = kUbatch;
    params.sampling.temp = 0;
    params.use_jinja = true;
    postprocess_cpu_params(params.cpuparams, nullptr);
    postprocess_cpu_params(params.cpuparams_batch, &params.cpuparams);
    threads = std::max(1, params.cpuparams.n_threads);
    auto model_params = common_model_params_to_llama(params);
    model_params.progress_callback = keep_loading;
    model_params.progress_callback_user_data = this;
    model = llama_model_load_from_file(weights.c_str(), model_params);
    if (model == nullptr || stop.load()) {
      release_model();
      return;
    }
    auto context_params = common_context_params_to_llama(params);
    context_params.abort_callback = should_abort;
    context_params.abort_callback_data = this;
    context = llama_init_from_model(model, context_params);
    if (context == nullptr) {
      release_model();
      return;
    }
    llama_set_abort_callback(context, should_abort, this);
    auto media_params = mtmd_context_params_default();
    media_params.use_gpu = params.mmproj_use_gpu;
    media_params.flash_attn_type = params.flash_attn_type;
    media_params.n_threads = threads;
    media_params.print_timings = true;
    media_params.warmup = params.warmup;
    media_params.image_min_tokens = params.image_min_tokens;
    media_params.image_max_tokens = params.image_max_tokens;
    const auto usage = mtmd_get_memory_usage(projector.c_str(), media_params);
    const int ubatch = static_cast<int>(llama_n_ubatch(context));
    if (usage.use_non_causal && usage.image_max_tokens > ubatch) {
      media_params.image_max_tokens = ubatch;
      media_params.image_min_tokens = std::min(media_params.image_min_tokens, ubatch);
    }
    vision = mtmd_init_from_file(projector.c_str(), model, media_params);
    if (vision == nullptr || !mtmd_support_audio(vision)) {
      release_model();
      return;
    }
    templates = common_chat_templates_init(model, "");
    if (!templates) {
      release_model();
      return;
    }
    common_params_sampling sampling;
    sampling.temp = 0;
    sampler = common_sampler_init(model, sampling);
    if (sampler == nullptr) {
      release_model();
      return;
    }
    batch.emplace(context);
    vocab = llama_model_get_vocab(model);
    const int rate = mtmd_get_audio_sample_rate(vision);
    sample_rate = rate > 0 ? rate : kPcmRate;
    llama_memory_clear(llama_get_memory(context), true);
    const double seconds = std::chrono::duration<double>(std::chrono::steady_clock::now() - started).count();
    load_seconds.store(seconds);
    loads.store(1);
    // Construído por último: o destrutor corre antes dos estáticos do ggml e ainda acha o contexto vivo.
    // O shutdown zera o ponteiro. Quem destrói a Machine antes do exit não deixa o estático chamar um Impl morto.
    struct ExitRelease {
      ~ExitRelease() {
        auto* impl = static_cast<Impl*>(exit_impl_slot().exchange(nullptr));
        if (impl != nullptr) {
          impl->shutdown();
        }
      }
    };
    static ExitRelease release;
    exit_impl_slot().store(this);
    char line[1024];
    std::snprintf(line, sizeof line, "Fala! modelo carregado em %s em %.1f s", weights.c_str(), seconds);
    log_line(line);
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

  bool eval_prompt(const std::string& formatted, mtmd_bitmap* bitmap, std::uint64_t job_epoch) {
    const std::string marker = mtmd_default_marker();
    std::vector<std::string> segments;
    std::size_t start = 0;
    std::size_t found = 0;
    while ((found = formatted.find(marker, start)) != std::string::npos) {
      segments.push_back(formatted.substr(start, found - start));
      start = found + marker.size();
    }
    segments.push_back(formatted.substr(start));
    if (segments.size() != 2) {
      return false;
    }
    std::vector<mtmd_input_text> texts(segments.size());
    std::vector<mtmd_input_part> parts;
    const mtmd_bitmap* media = bitmap;
    for (std::size_t index = 0; index < segments.size(); ++index) {
      texts[index] = {segments[index].data(), segments[index].size(), false, true};
      parts.push_back({&texts[index], nullptr});
      if (index + 1 < segments.size()) {
        parts.push_back({nullptr, media});
      }
    }
    std::vector<const mtmd_input_part*> part_pointers;
    part_pointers.reserve(parts.size());
    for (const auto& part : parts) {
      part_pointers.push_back(&part);
    }
    mtmd::input_chunks chunks(mtmd_input_chunks_init());
    const int tokenized = mtmd_tokenize_from_parts(vision, chunks.ptr.get(), part_pointers.data(),
                                                   part_pointers.size(), true);
    if (tokenized != 0 || !current(job_epoch)) {
      return false;
    }
    mtmd::batch_ptr media_batch;
    const std::size_t count = chunks.size();
    for (std::size_t index = 0; index < count; ++index) {
      if (!current(job_epoch)) {
        return false;
      }
      const auto* chunk = chunks[index];
      const auto kind = mtmd_input_chunk_get_type(chunk);
      if (kind == MTMD_INPUT_CHUNK_TYPE_TEXT) {
        llama_pos next = past;
        const int evaluated = mtmd_helper_eval_chunk_single(vision, context, chunk, past, 0, kBatch,
                                                            index + 1 == count, &next);
        if (evaluated != 0 || should_abort(this)) {
          return false;
        }
        past = next;
        continue;
      }
      float* embedding = nullptr;
      if (media_batch) {
        embedding = mtmd_batch_get_output_embd(media_batch.get(), chunk);
      }
      if (embedding == nullptr) {
        media_batch.reset(mtmd_batch_init(vision));
        if (mtmd_batch_add_chunk(media_batch.get(), chunk) != 0) {
          return false;
        }
        for (std::size_t next_index = index + 1; next_index < count; ++next_index) {
          const auto* next_chunk = chunks[next_index];
          if (mtmd_input_chunk_get_type(next_chunk) == MTMD_INPUT_CHUNK_TYPE_TEXT) {
            break;
          }
          if (mtmd_batch_add_chunk(media_batch.get(), next_chunk) != 0) {
            break;
          }
        }
        if (mtmd_batch_encode(media_batch.get()) != 0 || should_abort(this)) {
          return false;
        }
        embedding = mtmd_batch_get_output_embd(media_batch.get(), chunk);
      }
      if (embedding == nullptr) {
        return false;
      }
      llama_pos next = past;
      const int decoded = mtmd_helper_decode_image_chunk(vision, context, chunk, embedding, past, 0, kBatch, &next,
                                                         nullptr, nullptr);
      if (decoded != 0 || should_abort(this)) {
        return false;
      }
      past = next;
    }
    return current(job_epoch);
  }

  Transcript generate(std::uint64_t job_epoch, std::string& output) {
    output.clear();
    for (int step = 0; step < kPredict; ++step) {
      if (!current(job_epoch)) {
        return {};
      }
      const llama_token token = common_sampler_sample(sampler, context, -1);
      common_sampler_accept(sampler, token, true);
      if (llama_vocab_is_eog(vocab, token)) {
        break;
      }
      output += common_token_to_piece(context, token);
      batch->clear();
      batch->add(token, past++, 0, true);
      const int decoded = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch->get());
      if (decoded == 2 || should_abort(this)) {
        return {};
      }
      if (decoded != 0) {
        Transcript failed;
        failed.kind = TranscriptKind::failed;
        return failed;
      }
    }
    if (!current(job_epoch)) {
      return {};
    }
    return transcript_of_output(output);
  }

  std::string format_prompt() const {
    const std::string prompt = std::string(mtmd_default_marker()) + kPrompt;
    common_chat_msg message;
    message.role = "user";
    message.content = prompt;
    common_chat_templates_inputs inputs;
    inputs.messages.push_back(std::move(message));
    inputs.add_generation_prompt = true;
    inputs.use_jinja = true;
    inputs.enable_thinking = thinking.load();
    if (vocab != nullptr) {
      inputs.add_bos = llama_vocab_get_add_bos(vocab);
      inputs.add_eos = llama_vocab_get_add_eos(vocab);
    }
    return common_chat_templates_apply(templates.get(), inputs).prompt.str();
  }

  void handle(Job job) {
    if (stop.load() || epoch->load() != job.epoch) {
      return;
    }
    abort_infer.store(false);
    if (stop.load() || epoch->load() != job.epoch) {
      return;
    }
    if (loads.load() == 0) {
      load();
    }
    if (!current(job.epoch)) {
      return;
    }
    if (loads.load() == 0) {
      deliver_failed(job);
      return;
    }
    try {
      llama_memory_clear(llama_get_memory(context), true);
      past = 0;
      common_sampler_reset(sampler);
      const auto samples = pcm_f32(job.audio.bytes, kPcmRate, sample_rate);
      if (samples.empty()) {
        Transcript transcript;
        transcript.kind = TranscriptKind::nothing;
        deliver(job, std::move(transcript));
        return;
      }
      mtmd::bitmap_ptr bitmap(mtmd_bitmap_init_from_audio(samples.size(), samples.data()));
      if (!bitmap) {
        deliver_failed(job);
        return;
      }
      const std::string formatted = format_prompt();
      if (!eval_prompt(formatted, bitmap.get(), job.epoch)) {
        if (current(job.epoch)) {
          deliver_failed(job);
        }
        return;
      }
      std::string raw_text;
      Transcript transcript = generate(job.epoch, raw_text);
      {
        std::lock_guard<std::mutex> lock(raw_mu);
        raw = raw_text;
      }
      if (!current(job.epoch)) {
        return;
      }
      deliver(job, std::move(transcript));
    } catch (const std::exception& error) {
      log_line(std::string("Fala! fala: ") + error.what());
      if (current(job.epoch)) {
        deliver_failed(job);
      }
    } catch (...) {
      log_line("Fala! fala: erro inesperado");
      if (current(job.epoch)) {
        deliver_failed(job);
      }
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
  bool saw_mark = false;
  const auto speech = unquoted(trimmed(strip_controls(speech_body(output), &saw_mark)));
  if (speech.empty()) {
    transcript.kind = saw_mark ? TranscriptKind::marks_only : TranscriptKind::nothing;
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

MtmdSpeech::MtmdSpeech(std::filesystem::path weights, std::filesystem::path projector)
    : impl_(std::make_unique<Impl>(std::move(weights), std::move(projector))) {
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

void MtmdSpeech::shutdown() {
  if (impl_) {
    impl_->shutdown();
  }
}

MtmdSpeech::~MtmdSpeech() { shutdown(); }

void MtmdSpeech::abandon(Cancel) {
  impl_->abort_infer.store(true);
  impl_->epoch->fetch_add(1);
}

void MtmdSpeech::preload() {
  {
    std::lock_guard<std::mutex> lock(impl_->queue_mu);
    impl_->warm.store(true);
  }
  impl_->queue_cv.notify_one();
}

void MtmdSpeech::transcribe(Audio audio, Cancel cancel, std::function<void(TakeId, Transcript)> done) {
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

int MtmdSpeech::loads() const { return impl_->loads.load(); }

double MtmdSpeech::load_seconds() const { return impl_->load_seconds.load(); }

std::string MtmdSpeech::last_raw() const {
  std::lock_guard<std::mutex> lock(impl_->raw_mu);
  return impl_->raw;
}

void MtmdSpeech::set_thinking(bool enabled) { impl_->thinking.store(enabled); }

}  // namespace fala
