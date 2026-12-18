#include "ports/models.hpp"

#import <Foundation/Foundation.h>

#include <CommonCrypto/CommonDigest.h>

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <mutex>
#include <utility>
#include <vector>

extern "C" void fala_log_line(const char* line);

namespace fala {

constexpr std::uint64_t kWeightsBytes = 4590807392ULL;
constexpr std::uint64_t kProjectorBytes = 991552256ULL;
constexpr const char* kWeightsName = "gemma-4-E4B-it-Q4_0.gguf";
constexpr const char* kProjectorName = "mmproj-gemma-4-E4B-it-BF16.gguf";
// Revisão fixada pelo x-repo-commit de um HEAD. O hash é o x-linked-etag dessa revisão.
constexpr const char* kWeightsUrl =
    "https://huggingface.co/ggml-org/gemma-4-E4B-it-GGUF/resolve/a69f018d7678a2b9f5e705f8903d6fb29b9b25dc/"
    "gemma-4-E4B-it-Q4_0.gguf";
constexpr const char* kProjectorUrl =
    "https://huggingface.co/ggml-org/gemma-4-E4B-it-GGUF/resolve/a69f018d7678a2b9f5e705f8903d6fb29b9b25dc/"
    "mmproj-gemma-4-E4B-it-BF16.gguf";
constexpr const char* kWeightsSha = "a555b900214b477d8880e7832e0b8925e139b0159640036b09fe472b6f2097f2";
constexpr const char* kProjectorSha = "f77995e4b6a569ab8f0d1bfdb7e8da4a0fa5b9e6f309b9bf3bdb76164d75e29f";

struct Item {
  std::string url;
  std::filesystem::path path;
  std::uint64_t bytes = 0;
  std::string sha256;
};

struct Transfer {
  std::mutex mu;
  std::condition_variable idle;
  std::function<void()> watch;
  ModelProgress progress{};
  std::atomic<bool> quit{false};
  bool busy = false;
  bool running = false;
  std::uint64_t total = 0;
  std::uint64_t completed = 0;
  std::chrono::steady_clock::time_point started{};
  std::chrono::steady_clock::time_point last_ui{};
  struct Pace {
    std::chrono::steady_clock::time_point at{};
    std::uint64_t have = 0;
  };
  std::vector<Pace> pace;
  bool painted = false;
  FILE* file = nullptr;
  std::uint64_t offset = 0;
  int status = 0;
  bool ignore_body = false;
  std::size_t index = 0;
};

void log_line(const std::string& line) {
  std::fprintf(stderr, "%s\n", line.c_str());
  fala_log_line(line.c_str());
}

std::filesystem::path partial_path(const std::filesystem::path& path) { return path.string() + ".parcial"; }

std::uint64_t file_bytes(const std::filesystem::path& path) {
  std::error_code error;
  if (!std::filesystem::is_regular_file(path, error) || error) {
    return 0;
  }
  const auto size = std::filesystem::file_size(path, error);
  if (error) {
    return 0;
  }
  return static_cast<std::uint64_t>(size);
}

bool same_hash(std::string left, std::string right) {
  auto trim = [](std::string& text) {
    while (!text.empty() && (text.front() == '"' || text.front() == ' ')) {
      text.erase(text.begin());
    }
    while (!text.empty() && (text.back() == '"' || text.back() == ' ')) {
      text.pop_back();
    }
    for (char& letter : text) {
      letter = static_cast<char>(std::tolower(static_cast<unsigned char>(letter)));
    }
  };
  trim(left);
  trim(right);
  return !left.empty() && left == right;
}

std::string sha256_file(const std::filesystem::path& path) {
  std::ifstream in(path, std::ios::binary);
  if (!in) {
    return {};
  }
  CC_SHA256_CTX ctx;
  CC_SHA256_Init(&ctx);
  std::vector<char> buffer(64 * 1024);
  while (in) {
    in.read(buffer.data(), static_cast<std::streamsize>(buffer.size()));
    const auto count = in.gcount();
    if (count > 0) {
      CC_SHA256_Update(&ctx, buffer.data(), static_cast<CC_LONG>(count));
    }
  }
  unsigned char digest[CC_SHA256_DIGEST_LENGTH];
  CC_SHA256_Final(digest, &ctx);
  static const char* hex = "0123456789abcdef";
  std::string out(CC_SHA256_DIGEST_LENGTH * 2, '0');
  for (int index = 0; index < CC_SHA256_DIGEST_LENGTH; ++index) {
    out[static_cast<std::size_t>(index) * 2] = hex[digest[index] >> 4];
    out[static_cast<std::size_t>(index) * 2 + 1] = hex[digest[index] & 0xf];
  }
  return out;
}

void publish(const std::shared_ptr<Transfer>& transfer, bool force) {
  struct Tick {
    std::shared_ptr<Transfer> transfer;
  };
  bool send = false;
  {
    std::lock_guard<std::mutex> lock(transfer->mu);
    const auto now = std::chrono::steady_clock::now();
    if (force || !transfer->painted || now - transfer->last_ui >= std::chrono::milliseconds(500)) {
      transfer->last_ui = now;
      transfer->painted = true;
      send = true;
    }
  }
  if (!send) {
    return;
  }
  auto* tick = new Tick{transfer};
  dispatch_async_f(dispatch_get_main_queue(), tick, [](void* context) {
    std::unique_ptr<Tick> tick(static_cast<Tick*>(context));
    std::function<void()> watch;
    {
      std::lock_guard<std::mutex> lock(tick->transfer->mu);
      watch = tick->transfer->watch;
    }
    if (watch) {
      watch();
    }
  });
}

void note_fraction(const std::shared_ptr<Transfer>& transfer, std::uint64_t have) {
  std::lock_guard<std::mutex> lock(transfer->mu);
  double fraction = 0;
  if (transfer->total == 0) {
    fraction = 1;
  } else {
    fraction = static_cast<double>(have) / static_cast<double>(transfer->total);
  }
  if (fraction < transfer->progress.fraction) {
    fraction = transfer->progress.fraction;
  }
  if (fraction > 1) {
    fraction = 1;
  }
  const auto now = std::chrono::steady_clock::now();
  transfer->pace.push_back(Transfer::Pace{now, have});
  const auto cut = now - std::chrono::seconds(10);
  while (transfer->pace.size() > 2 && transfer->pace[1].at < cut) {
    transfer->pace.erase(transfer->pace.begin());
  }
  const auto since = transfer->started.time_since_epoch().count() == 0 ? std::chrono::milliseconds::zero()
                                                                        : std::chrono::duration_cast<std::chrono::milliseconds>(now - transfer->started);
  const auto sample = std::chrono::duration_cast<std::chrono::milliseconds>(transfer->pace.back().at - transfer->pace.front().at);
  const std::uint64_t gained = transfer->pace.back().have - transfer->pace.front().have;
  const std::uint64_t left = transfer->total > have ? transfer->total - have : 0;
  transfer->progress.kind = ModelProgressKind::fetching;
  transfer->progress.fraction = fraction;
  transfer->progress.minutes = eta_minutes(since, sample, gained, left);
}

void mark_failed(const std::shared_ptr<Transfer>& transfer, const char* reason) {
  {
    std::lock_guard<std::mutex> lock(transfer->mu);
    transfer->running = false;
    transfer->busy = false;
    transfer->progress.kind = ModelProgressKind::failed;
  }
  transfer->idle.notify_all();
  log_line(std::string("Fala! download falhou: ") + reason);
  publish(transfer, true);
}

void mark_idle(const std::shared_ptr<Transfer>& transfer) {
  {
    std::lock_guard<std::mutex> lock(transfer->mu);
    transfer->running = false;
    transfer->busy = false;
  }
  transfer->idle.notify_all();
}

bool host_allowed(NSString* host) {
  if (host.length == 0) {
    return false;
  }
  NSString* lower = host.lowercaseString;
  if ([lower isEqualToString:@"127.0.0.1"] || [lower isEqualToString:@"localhost"]) {
    return true;
  }
  auto ends = [&](NSString* suffix) {
    return [lower isEqualToString:suffix] || [lower hasSuffix:[@"." stringByAppendingString:suffix]];
  };
  // O hub responde 302 para o CDN em hf.co. Sem esse salto o arquivo não chega.
  return ends(@"huggingface.co") || ends(@"hf.co");
}

std::uint64_t content_range_start(NSString* header) {
  if (header.length == 0) {
    return static_cast<std::uint64_t>(-1);
  }
  NSRange bytes = [header rangeOfString:@"bytes "];
  if (bytes.location == NSNotFound) {
    return static_cast<std::uint64_t>(-1);
  }
  NSString* rest = [header substringFromIndex:bytes.location + bytes.length];
  NSRange dash = [rest rangeOfString:@"-"];
  if (dash.location == NSNotFound || dash.location == 0) {
    return static_cast<std::uint64_t>(-1);
  }
  return strtoull(rest.UTF8String, nullptr, 10);
}

struct LocalModels::Body {
  ModelSpec spec;
  std::shared_ptr<Transfer> transfer = std::make_shared<Transfer>();
  id session = nil;
};

}  // namespace fala

@interface FalaSession : NSObject <NSURLSessionDataDelegate>
- (instancetype)initWithSpec:(fala::ModelSpec)spec transfer:(std::shared_ptr<fala::Transfer>)transfer;
- (void)begin;
- (void)stop;
@end

@implementation FalaSession {
  std::shared_ptr<fala::Transfer> transfer_;
  std::vector<fala::Item> items_;
  NSURLSession* session_;
  dispatch_queue_t queue_;
  NSURLSessionDataTask* task_;
  std::size_t index_;
  NSInteger generation_;
  NSInteger taskGeneration_;
  BOOL settled_;
}

- (instancetype)initWithSpec:(fala::ModelSpec)spec transfer:(std::shared_ptr<fala::Transfer>)transfer {
  self = [super init];
  if (self == nil) {
    return nil;
  }
  transfer_ = std::move(transfer);
  items_.push_back(fala::Item{std::move(spec.weights_url), std::move(spec.weights), spec.weights_bytes,
                              std::move(spec.weights_sha256)});
  items_.push_back(fala::Item{std::move(spec.projector_url), std::move(spec.projector), spec.projector_bytes,
                              std::move(spec.projector_sha256)});
  queue_ = dispatch_queue_create("com.fala.Fala.download", DISPATCH_QUEUE_SERIAL);
  return self;
}

- (void)ensureSession {
  if (session_ != nil) {
    return;
  }
  NSURLSessionConfiguration* config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
  config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
  config.URLCache = nil;
  config.HTTPCookieStorage = nil;
  config.URLCredentialStorage = nil;
  config.HTTPShouldSetCookies = NO;
  config.waitsForConnectivity = NO;
  config.timeoutIntervalForRequest = 60;
  config.timeoutIntervalForResource = 24 * 60 * 60;
  NSOperationQueue* ops = [[NSOperationQueue alloc] init];
  ops.underlyingQueue = queue_;
  ops.maxConcurrentOperationCount = 1;
  session_ = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:ops];
}

- (void)begin {
  [self ensureSession];
  dispatch_async(queue_, ^{
    generation_ += 1;
    settled_ = NO;
    index_ = 0;
    transfer_->completed = 0;
    [self pump];
  });
}

- (void)stop {
  transfer_->quit.store(true);
  NSURLSession* session = session_;
  session_ = nil;
  [session invalidateAndCancel];
  if (session == nil) {
    fala::mark_idle(transfer_);
  }
}

- (void)closeFile {
  if (transfer_->file != nullptr) {
    std::fflush(transfer_->file);
    std::fclose(transfer_->file);
    transfer_->file = nullptr;
  }
}

- (void)fail:(const char*)reason removePartial:(BOOL)removePartial {
  if (settled_) {
    return;
  }
  settled_ = YES;
  [self closeFile];
  if (task_ != nil) {
    [task_ cancel];
    task_ = nil;
  }
  if (removePartial && index_ < items_.size()) {
    std::error_code error;
    std::filesystem::remove(fala::partial_path(items_[index_].path), error);
  }
  fala::mark_failed(transfer_, reason);
}

- (BOOL)openPartial:(std::uint64_t)offset truncate:(BOOL)truncate {
  [self closeFile];
  const auto partial = fala::partial_path(items_[index_].path);
  std::error_code error;
  std::filesystem::create_directories(partial.parent_path(), error);
  if (truncate) {
    std::filesystem::remove(partial, error);
    offset = 0;
  }
  transfer_->file = std::fopen(partial.c_str(), offset > 0 ? "ab" : "wb");
  transfer_->offset = offset;
  return transfer_->file != nullptr;
}

- (void)pump {
  if (transfer_->quit.load()) {
    [self closeFile];
    fala::mark_idle(transfer_);
    return;
  }
  while (index_ < items_.size()) {
    const auto& item = items_[index_];
    if (fala::file_bytes(item.path) == item.bytes && item.bytes > 0) {
      transfer_->completed += item.bytes;
      fala::note_fraction(transfer_, transfer_->completed);
      index_ += 1;
      continue;
    }
    const auto partial = fala::partial_path(item.path);
    auto have = fala::file_bytes(partial);
    if (have > item.bytes) {
      std::error_code error;
      std::filesystem::remove(partial, error);
      have = 0;
    }
    if (have == item.bytes && item.bytes > 0) {
      if (!fala::same_hash(fala::sha256_file(partial), item.sha256)) {
        [self fail:"hash" removePartial:YES];
        return;
      }
      std::error_code error;
      std::filesystem::rename(partial, item.path, error);
      if (error) {
        [self fail:"rede" removePartial:NO];
        return;
      }
      transfer_->completed += item.bytes;
      fala::note_fraction(transfer_, transfer_->completed);
      index_ += 1;
      continue;
    }
    if (![self openPartial:have truncate:NO]) {
      [self fail:"sem espaço" removePartial:NO];
      return;
    }
    [self startItem:have];
    return;
  }
  [self closeFile];
  const double seconds =
      std::chrono::duration<double>(std::chrono::steady_clock::now() - transfer_->started).count();
  {
    std::lock_guard<std::mutex> lock(transfer_->mu);
    transfer_->running = false;
    transfer_->busy = false;
    transfer_->progress.kind = fala::ModelProgressKind::ready;
    transfer_->progress.fraction = 1;
  }
  transfer_->idle.notify_all();
  char line[128];
  std::snprintf(line, sizeof line, "Fala! download terminou em %.1f s", seconds);
  fala::log_line(line);
  fala::publish(transfer_, true);
}

- (void)startItem:(std::uint64_t)offset {
  if (transfer_->quit.load()) {
    [self closeFile];
    fala::mark_idle(transfer_);
    return;
  }
  NSURL* url = [NSURL URLWithString:[NSString stringWithUTF8String:items_[index_].url.c_str()]];
  if (url == nil) {
    [self fail:"rede" removePartial:NO];
    return;
  }
  NSMutableURLRequest* request = [NSMutableURLRequest requestWithURL:url];
  request.HTTPMethod = @"GET";
  request.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
  [request setValue:nil forHTTPHeaderField:@"Authorization"];
  taskGeneration_ = generation_;
  transfer_->status = 0;
  transfer_->ignore_body = false;
  if (offset > 0) {
    [request setValue:[NSString stringWithFormat:@"bytes=%llu-", static_cast<unsigned long long>(offset)]
        forHTTPHeaderField:@"Range"];
  }
  task_ = [session_ dataTaskWithRequest:request];
  [task_ resume];
}

- (void)URLSession:(NSURLSession*)session
              task:(NSURLSessionTask*)task
willPerformHTTPRedirection:(NSHTTPURLResponse*)response
        newRequest:(NSURLRequest*)request
 completionHandler:(void (^)(NSURLRequest* _Nullable))completionHandler {
  (void)session;
  (void)response;
  if (!fala::host_allowed(request.URL.host)) {
    completionHandler(nil);
    return;
  }
  NSMutableURLRequest* next = [request mutableCopy];
  NSString* range = task.originalRequest.allHTTPHeaderFields[@"Range"];
  if (range.length > 0) {
    [next setValue:range forHTTPHeaderField:@"Range"];
  }
  [next setValue:nil forHTTPHeaderField:@"Authorization"];
  completionHandler(next);
}

- (void)URLSession:(NSURLSession*)session
          dataTask:(NSURLSessionDataTask*)task
didReceiveResponse:(NSURLResponse*)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
  (void)session;
  (void)task;
  auto* http = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse*)response : nil;
  const NSInteger status = http == nil ? 0 : http.statusCode;
  transfer_->status = static_cast<int>(status);
  if (status != 200 && status != 206) {
    transfer_->ignore_body = true;
    completionHandler(NSURLSessionResponseCancel);
    return;
  }
  if (status == 206) {
    const auto start = fala::content_range_start(http.allHeaderFields[@"Content-Range"]);
    if (start != transfer_->offset) {
      transfer_->ignore_body = true;
      completionHandler(NSURLSessionResponseCancel);
      return;
    }
  } else if (transfer_->offset > 0) {
    if (![self openPartial:0 truncate:YES]) {
      transfer_->ignore_body = true;
      completionHandler(NSURLSessionResponseCancel);
      return;
    }
  }
  completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession*)session dataTask:(NSURLSessionDataTask*)task didReceiveData:(NSData*)data {
  (void)session;
  (void)task;
  if (transfer_->quit.load() || transfer_->ignore_body || transfer_->file == nullptr || data.length == 0) {
    return;
  }
  const auto* bytes = static_cast<const char*>(data.bytes);
  std::size_t left = data.length;
  while (left > 0) {
    const auto wrote = std::fwrite(bytes, 1, left, transfer_->file);
    if (wrote == 0) {
      transfer_->ignore_body = true;
      [task_ cancel];
      return;
    }
    bytes += wrote;
    left -= wrote;
    transfer_->offset += wrote;
  }
  std::fflush(transfer_->file);
  fala::note_fraction(transfer_, transfer_->completed + transfer_->offset);
  fala::publish(transfer_, false);
}

- (void)URLSession:(NSURLSession*)session task:(NSURLSessionTask*)task didCompleteWithError:(NSError*)error {
  (void)session;
  (void)task;
  if (taskGeneration_ != generation_) {
    return;
  }
  task_ = nil;
  if (settled_) {
    return;
  }
  if (transfer_->quit.load()) {
    [self closeFile];
    fala::mark_idle(transfer_);
    return;
  }
  if (transfer_->ignore_body || error != nil || (transfer_->status != 200 && transfer_->status != 206)) {
    [self fail:"rede" removePartial:NO];
    return;
  }
  [self closeFile];
  const auto& item = items_[index_];
  const auto partial = fala::partial_path(item.path);
  if (fala::file_bytes(partial) != item.bytes || !fala::same_hash(fala::sha256_file(partial), item.sha256)) {
    [self fail:"hash" removePartial:YES];
    return;
  }
  std::error_code rename_error;
  std::filesystem::rename(partial, item.path, rename_error);
  if (rename_error) {
    [self fail:"rede" removePartial:NO];
    return;
  }
  transfer_->completed += item.bytes;
  fala::note_fraction(transfer_, transfer_->completed);
  index_ += 1;
  [self pump];
}

- (void)URLSession:(NSURLSession*)session didBecomeInvalidWithError:(NSError*)error {
  (void)session;
  (void)error;
  [self closeFile];
  fala::mark_idle(transfer_);
}

@end

namespace fala {

LocalModels::LocalModels(ModelSpec spec) : body_(std::make_unique<Body>()) {
  body_->spec = spec;
  body_->transfer->total = spec.weights_bytes + spec.projector_bytes;
  const bool there = ready();
  body_->transfer->progress.kind = there ? ModelProgressKind::ready : ModelProgressKind::fetching;
  body_->transfer->progress.fraction = there ? 1 : 0;
  body_->session = [[FalaSession alloc] initWithSpec:std::move(spec) transfer:body_->transfer];
}

LocalModels::~LocalModels() { cancel(); }

bool LocalModels::ready() {
  return file_bytes(body_->spec.weights) == body_->spec.weights_bytes && body_->spec.weights_bytes > 0 &&
         file_bytes(body_->spec.projector) == body_->spec.projector_bytes && body_->spec.projector_bytes > 0;
}

void LocalModels::watch(std::function<void()> changed) {
  std::lock_guard<std::mutex> lock(body_->transfer->mu);
  body_->transfer->watch = std::move(changed);
}

ModelProgress LocalModels::progress() {
  std::lock_guard<std::mutex> lock(body_->transfer->mu);
  return body_->transfer->progress;
}

void LocalModels::cancel() {
  if (body_ == nullptr || body_->session == nil) {
    return;
  }
  FalaSession* session = body_->session;
  body_->session = nil;
  [session stop];
  std::unique_lock<std::mutex> lock(body_->transfer->mu);
  body_->transfer->idle.wait_for(lock, std::chrono::seconds(5), [&] { return !body_->transfer->busy; });
}

FetchStart LocalModels::fetch() {
  if (body_->transfer->quit.load()) {
    return FetchStart::failed;
  }
  if (ready()) {
    std::lock_guard<std::mutex> lock(body_->transfer->mu);
    body_->transfer->progress.kind = ModelProgressKind::ready;
    body_->transfer->progress.fraction = 1;
    return FetchStart::already;
  }
  {
    std::lock_guard<std::mutex> lock(body_->transfer->mu);
    if (body_->transfer->running) {
      return FetchStart::started;
    }
  }
  std::error_code error;
  std::filesystem::create_directories(body_->spec.weights.parent_path(), error);
  std::filesystem::create_directories(body_->spec.projector.parent_path(), error);
  const Item files[] = {
      {body_->spec.weights_url, body_->spec.weights, body_->spec.weights_bytes, body_->spec.weights_sha256},
      {body_->spec.projector_url, body_->spec.projector, body_->spec.projector_bytes, body_->spec.projector_sha256},
  };
  std::uint64_t have = 0;
  std::uint64_t missing = 0;
  for (const auto& item : files) {
    if (file_bytes(item.path) == item.bytes) {
      have += item.bytes;
      continue;
    }
    auto partial = file_bytes(partial_path(item.path));
    if (partial > item.bytes) {
      partial = 0;
    }
    have += partial;
    missing += item.bytes - partial;
  }
  auto room = [&](const std::filesystem::path& directory, std::uint64_t need) {
    if (need == 0) {
      return true;
    }
    const auto space = std::filesystem::space(directory, error);
    if (error) {
      return false;
    }
    const auto available = static_cast<std::uint64_t>(space.available);
    if (need > available) {
      return false;
    }
    const auto margin = need / 10;
    return margin <= available - need;
  };
  std::uint64_t weights_missing = 0;
  std::uint64_t projector_missing = 0;
  if (file_bytes(files[0].path) != files[0].bytes) {
    auto partial = file_bytes(partial_path(files[0].path));
    if (partial > files[0].bytes) {
      partial = 0;
    }
    weights_missing = files[0].bytes - partial;
  }
  if (file_bytes(files[1].path) != files[1].bytes) {
    auto partial = file_bytes(partial_path(files[1].path));
    if (partial > files[1].bytes) {
      partial = 0;
    }
    projector_missing = files[1].bytes - partial;
  }
  const bool same_volume = body_->spec.weights.parent_path() == body_->spec.projector.parent_path();
  const bool fits = same_volume ? room(body_->spec.weights.parent_path(), missing)
                                : room(body_->spec.weights.parent_path(), weights_missing) &&
                                      room(body_->spec.projector.parent_path(), projector_missing);
  if (!fits) {
    {
      std::lock_guard<std::mutex> lock(body_->transfer->mu);
      body_->transfer->progress.kind = ModelProgressKind::failed;
    }
    log_line("Fala! download falhou: sem espaço");
    return FetchStart::failed;
  }
  {
    std::lock_guard<std::mutex> lock(body_->transfer->mu);
    body_->transfer->running = true;
    body_->transfer->busy = true;
    body_->transfer->started = std::chrono::steady_clock::now();
    body_->transfer->painted = false;
    body_->transfer->progress.kind = ModelProgressKind::fetching;
    double fraction = 0;
    if (body_->transfer->total > 0) {
      fraction = static_cast<double>(have) / static_cast<double>(body_->transfer->total);
    }
    body_->transfer->progress.fraction = fraction;
  }
  if (have > 0) {
    char line[128];
    std::snprintf(line, sizeof line, "Fala! download retomado em %llu", static_cast<unsigned long long>(have));
    log_line(line);
  } else {
    log_line("Fala! download começou");
  }
  FalaSession* session = body_->session;
  [session begin];
  return FetchStart::started;
}

ModelSpec named_model(const std::filesystem::path& directory) {
  ModelSpec spec;
  spec.weights = directory / kWeightsName;
  spec.projector = directory / kProjectorName;
  spec.weights_bytes = kWeightsBytes;
  spec.projector_bytes = kProjectorBytes;
  spec.weights_url = kWeightsUrl;
  spec.projector_url = kProjectorUrl;
  spec.weights_sha256 = kWeightsSha;
  spec.projector_sha256 = kProjectorSha;
  return spec;
}

}  // namespace fala
