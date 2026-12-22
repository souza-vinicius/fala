#pragma once

#include "fala/ports.hpp"

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

namespace fala {

constexpr std::int64_t kPasteMark = 0x46414c41;

void post_field_paste();
bool paste_in_flight();

// O tap de teclado do shell roda na thread principal e segura o Cmd+V postado até ser atendido.
// attach_paste_tap dá ao empréstimo o run loop desse tap. note_paste_event conta o Cmd+V que passou.
void attach_paste_tap(CFRunLoopSourceRef source);
void note_paste_event(CGEventRef event, CGEventType type);

class NsPasteboard : public Pasteboard {
 public:
  explicit NsPasteboard(std::string name);
  BorrowOutcome borrow(const PlainText& text) override;
  void replace(const PlainText& text) override;
  void on_paste(std::function<void()> paste);
  void set_data(const std::string& type, const std::vector<unsigned char>& bytes);
  std::string string() const;
  std::vector<std::string> types() const;
  std::vector<unsigned char> data(const std::string& type) const;

 private:
  std::string name_;
  std::function<void()> paste_;
};

bool front_stayed(const std::function<void()>& body);

}  // namespace fala
