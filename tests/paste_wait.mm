// O empréstimo de ponta a ponta: o Fala! posta o Cmd+V num campo que só aceita colagem, e o campo
// precisa receber o texto da tomada, não a cópia que a pessoa tinha antes. O tap de teclado roda na
// thread principal, como no shell, porque é ele que segura o Cmd+V até o Fala! devolver o controle.
// Precisa de Acessibilidade: sem ela, o tap não nasce e o Cmd+V postado não chega a ninguém.

#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>

#include "fala/types.hpp"
#include "ports/pasteboard.hpp"

#include <chrono>
#include <cstdio>
#include <iostream>
#include <spawn.h>
#include <stdexcept>
#include <string>
#include <thread>
#include <unistd.h>

extern char** environ;
extern "C" AXUIElementRef focused_app_copy(void);
extern "C" bool activate_process(int pid);

namespace {

int failures = 0;

#define CHECK(cond)                                                           \
  do {                                                                        \
    if (!(cond)) {                                                            \
      std::cerr << __FILE__ << ":" << __LINE__ << ": CHECK " #cond "\n";      \
      ++failures;                                                             \
    }                                                                         \
  } while (0)

struct Host {
  pid_t pid;
  int in;
  int out;
};

std::string read_line(int fd) {
  std::string line;
  char byte = 0;
  while (read(fd, &byte, 1) == 1) {
    if (byte == '\n') {
      return line;
    }
    line.push_back(byte);
  }
  return line;
}

void say(Host& host, const std::string& line) {
  const std::string full = line + "\n";
  if (write(host.in, full.data(), full.size()) != static_cast<ssize_t>(full.size())) {
    throw std::runtime_error("campo sem pedido");
  }
}

Host open_host() {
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
  char* argv[] = {const_cast<char*>("./tests/field_host"), nullptr};
  posix_spawn(&pid, "./tests/field_host", &actions, nullptr, argv, environ);
  posix_spawn_file_actions_destroy(&actions);
  close(in_pipe[0]);
  close(out_pipe[1]);
  Host host{pid, in_pipe[1], out_pipe[0]};
  if (read_line(host.out).rfind("READY", 0) != 0) {
    throw std::runtime_error("campo sem READY");
  }
  return host;
}

bool front_is(pid_t pid) {
  AXUIElementRef app = focused_app_copy();
  if (app == nullptr) {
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

fala::PlainText text_of(const char* text) { return fala::accept_plain(text).value(); }

CFMachPortRef tap = nullptr;

CGEventRef pass(CGEventTapProxy, CGEventType type, CGEventRef event, void*) {
  if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
    CGEventTapEnable(tap, true);
    return event;
  }
  fala::note_paste_event(event, type);
  return event;
}

void install_tap() {
  const CGEventMask mask =
      CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp) | CGEventMaskBit(kCGEventFlagsChanged);
  tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault, mask, pass, nullptr);
  if (tap == nullptr) {
    throw std::runtime_error("o tap não nasceu");
  }
  CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0);
  CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
  fala::attach_paste_tap(source);
  CGEventTapEnable(tap, true);
}

// Depois do empréstimo o shell volta ao run loop. O campo recebe o que ficou na área quando o Cmd+V chega.
void settle() { CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.0, false); }

void check_paste(Host& host, fala::NsPasteboard& board, const char* mode) {
  say(host, mode);
  if (read_line(host.out).rfind("READY", 0) != 0) {
    throw std::runtime_error("campo sem READY");
  }
  CHECK(wait_front(host.pid));
  board.replace(text_of("antes"));
  const auto started = std::chrono::steady_clock::now();
  const auto outcome = board.borrow(text_of("durante"));
  const auto spent =
      std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - started).count();
  settle();
  say(host, "valor");
  const std::string got = read_line(host.out);
  std::cout << mode << ": o campo recebeu \"" << got.substr(got.find(' ') + 1) << "\", empréstimo em " << spent
            << " ms\n";
  CHECK(outcome == fala::BorrowOutcome::restored);
  CHECK(got == "VALOR durante");
  CHECK(board.string() == "antes");
}

}  // namespace

int main() {
  @autoreleasepool {
    [NSApplication sharedApplication];
    if (!AXIsProcessTrusted()) {
      std::cerr << "paste_wait: este processo não tem Acessibilidade. Rode num terminal que tenha a permissão.\n";
      return 2;
    }
    NSPasteboard* general = [NSPasteboard generalPasteboard];
    NSMutableArray<NSPasteboardItem*>* saved = [NSMutableArray array];
    for (NSPasteboardItem* item in general.pasteboardItems) {
      NSPasteboardItem* copy = [[NSPasteboardItem alloc] init];
      for (NSString* type in item.types) {
        NSData* data = [item dataForType:type];
        if (data != nil) {
          [copy setData:data forType:type];
        }
      }
      [saved addObject:copy];
    }

    install_tap();
    fala::NsPasteboard board(NSPasteboardNameGeneral.UTF8String);
    board.on_paste([] { fala::post_field_paste(); });
    Host host = open_host();
    try {
      check_paste(host, board, "colagem");
      check_paste(host, board, "colagem-lenta");
    } catch (const std::exception& error) {
      std::cerr << "paste_wait: " << error.what() << "\n";
      ++failures;
    }
    say(host, "quit");

    [general clearContents];
    if (saved.count > 0) {
      [general writeObjects:saved];
    }
  }
  if (failures != 0) {
    std::cerr << "paste_wait: " << failures << " falha(s)\n";
    return 1;
  }
  std::cout << "paste_wait ok\n";
  return 0;
}
