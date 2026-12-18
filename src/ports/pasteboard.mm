#import "ports/pasteboard.hpp"

#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

#include <atomic>

namespace fala {
namespace {

std::atomic<int> posting_paste{0};

}  // namespace

void post_field_paste() {
  posting_paste.fetch_add(1);
  const auto post = [](CGKeyCode key, bool down, CGEventFlags flags) {
    CGEventRef event = CGEventCreateKeyboardEvent(nullptr, key, down);
    CGEventSetFlags(event, flags);
    CGEventSetIntegerValueField(event, kCGEventSourceUserData, kPasteMark);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
  };
  const CGEventFlags command = kCGEventFlagMaskCommand;
  post(kVK_Command, true, command);
  post(kVK_ANSI_V, true, command);
  post(kVK_ANSI_V, false, command);
  post(kVK_Command, false, 0);
  posting_paste.fetch_sub(1);
}

bool paste_in_flight() { return posting_paste.load() > 0; }

namespace {

NSPasteboard* board_named(const std::string& name) {
  return [NSPasteboard pasteboardWithName:[NSString stringWithUTF8String:name.c_str()]];
}

}  // namespace

NsPasteboard::NsPasteboard(std::string name) : name_(std::move(name)) {}

void NsPasteboard::on_paste(std::function<void()> paste) { paste_ = std::move(paste); }

std::string NsPasteboard::string() const {
  NSString* text = [board_named(name_) stringForType:NSPasteboardTypeString];
  if (text == nil) {
    return {};
  }
  return text.UTF8String;
}

void NsPasteboard::set_data(const std::string& type, const std::vector<unsigned char>& bytes) {
  NSPasteboard* board = board_named(name_);
  NSPasteboardItem* item = [[NSPasteboardItem alloc] init];
  NSData* data = [NSData dataWithBytes:bytes.data() length:bytes.size()];
  [item setData:data forType:[NSString stringWithUTF8String:type.c_str()]];
  [board clearContents];
  [board writeObjects:@[item]];
}

std::vector<unsigned char> NsPasteboard::data(const std::string& type) const {
  NSData* data = [board_named(name_) dataForType:[NSString stringWithUTF8String:type.c_str()]];
  if (data == nil) {
    return {};
  }
  auto* bytes = static_cast<const unsigned char*>(data.bytes);
  return std::vector<unsigned char>(bytes, bytes + data.length);
}

bool front_stayed(const std::function<void()>& body) {
  NSRunningApplication* before = [NSWorkspace sharedWorkspace].frontmostApplication;
  body();
  NSRunningApplication* after = [NSWorkspace sharedWorkspace].frontmostApplication;
  if (before == nil || after == nil) {
    return before == after;
  }
  return before.processIdentifier == after.processIdentifier;
}

BorrowOutcome NsPasteboard::borrow(const PlainText& text) {
  NSPasteboard* board = board_named(name_);
  NSMutableArray<NSPasteboardItem*>* saved = [NSMutableArray array];
  for (NSPasteboardItem* item in board.pasteboardItems) {
    NSPasteboardItem* copy = [[NSPasteboardItem alloc] init];
    for (NSString* type in item.types) {
      NSData* data = [item dataForType:type];
      if (data == nil) {
        return BorrowOutcome::unrestorable;
      }
      [copy setData:data forType:type];
    }
    [saved addObject:copy];
  }
  [board clearContents];
  [board setString:[NSString stringWithUTF8String:text.value().c_str()] forType:NSPasteboardTypeString];
  const NSInteger written = board.changeCount;
  if (paste_) {
    paste_();
  }
  if (board.changeCount != written) {
    return BorrowOutcome::person_copied;
  }
  [board clearContents];
  if (saved.count > 0) {
    [board writeObjects:saved];
  }
  return BorrowOutcome::restored;
}

void NsPasteboard::replace(const PlainText& text) {
  NSPasteboard* board = board_named(name_);
  [board clearContents];
  [board setString:[NSString stringWithUTF8String:text.value().c_str()] forType:NSPasteboardTypeString];
}

}  // namespace fala
