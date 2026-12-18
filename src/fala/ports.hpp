#pragma once

#include "fala/internal.hpp"

#include <chrono>
#include <cstdint>
#include <functional>
#include <string>

namespace fala {

std::optional<PlainText> accept_plain(std::string text);

// Minutos que faltam, para cima. Devolve -1 nos primeiros 3 s ou sem taxa.
int eta_minutes(std::chrono::milliseconds since_start, std::chrono::milliseconds sample, std::uint64_t gained,
                std::uint64_t left);

struct FieldRect {
  double x = 0;
  double y = 0;
  double width = 0;
  double height = 0;
};

// Opacidade do realce, de 0,22 a zero em 1,9 s, com o ease-out do protótipo.
double insertion_flash_alpha(double seconds);

class Speech {
 public:
  virtual ~Speech() = default;
  virtual void transcribe(Audio audio, Cancel cancel,
                          std::function<void(TakeId, Transcript)> done) = 0;
  virtual void abandon(Cancel cancel) = 0;
  // O download terminou: a carga começa sem esperar a primeira tomada.
  virtual void preload() {}

 protected:
  static std::optional<PlainText> plain(std::string text) { return accept_plain(std::move(text)); }
};

class Mic {
 public:
  virtual ~Mic() = default;
  virtual void start() = 0;
  virtual Audio stop() = 0;
  virtual bool silent(const Audio& audio) = 0;
};

class Field {
 public:
  virtual ~Field() = default;
  virtual Capture capture() = 0;
  virtual Still still(FieldToken token) = 0;
  virtual WriteOutcome write_and_read_back(FieldToken token, const PlainText& text) = 0;
  // Antes da cola por empréstimo: guarda o trecho que o texto vai ocupar.
  virtual void prepare_insertion(FieldToken token, const PlainText& text) { (void)token; (void)text; }
  // Depois da cola. entered falso apaga o retângulo.
  virtual void finish_insertion(bool entered) { (void)entered; }
  virtual std::optional<FieldRect> inserted_bounds() const { return std::nullopt; }
};

class Pasteboard {
 public:
  virtual ~Pasteboard() = default;
  virtual BorrowOutcome borrow(const PlainText& text) = 0;
  virtual void replace(const PlainText& text) = 0;
};

class Models {
 public:
  virtual ~Models() = default;
  virtual bool ready() = 0;
  virtual FetchStart fetch() = 0;
  virtual ModelProgress progress() = 0;
  // A porta chama na thread principal quando o andamento muda.
  virtual void watch(std::function<void()> changed) { (void)changed; }
};

class Permissions {
 public:
  virtual ~Permissions() = default;
  virtual std::set<Blocker> missing(Source source, Key shortcut) = 0;
};

class ClipStore {
 public:
  virtual ~ClipStore() = default;
  virtual std::vector<Clip> load() = 0;
  virtual void replace_all(const std::vector<Clip>& clips) = 0;
};

class Clock {
 public:
  virtual ~Clock() = default;
  virtual void every(Duration interval, std::function<void(Instant)> fire) = 0;
};

struct Deps {
  Mic* mic = nullptr;
  Field* field = nullptr;
  Pasteboard* pasteboard = nullptr;
  Speech* speech = nullptr;
  Models* models = nullptr;
  Permissions* permissions = nullptr;
  ClipStore* clips = nullptr;
  Clock* clock = nullptr;
  Key default_shortcut{};
};

}  // namespace fala
