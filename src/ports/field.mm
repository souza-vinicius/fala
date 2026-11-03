#import "ports/field.hpp"

#import "fala/seams.hpp"

#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/Foundation.h>

#include <unistd.h>

#include <unordered_map>

namespace fala {
namespace {

AXUIElementRef copy_focused() {
  AXUIElementRef system = AXUIElementCreateSystemWide();
  AXUIElementRef app = nullptr;
  AXError error = AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute, (CFTypeRef*)&app);
  CFRelease(system);
  if (error != kAXErrorSuccess || app == nullptr) {
    return nullptr;
  }
  pid_t pid = 0;
  if (AXUIElementGetPid(app, &pid) != kAXErrorSuccess || pid == getpid()) {
    CFRelease(app);
    return nullptr;
  }
  AXUIElementRef element = nullptr;
  error = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute, (CFTypeRef*)&element);
  CFRelease(app);
  if (error != kAXErrorSuccess) {
    return nullptr;
  }
  return element;
}

bool password_field(AXUIElementRef element) {
  CFTypeRef role = nullptr;
  CFTypeRef subrole = nullptr;
  AXUIElementCopyAttributeValue(element, kAXRoleAttribute, &role);
  AXUIElementCopyAttributeValue(element, kAXSubroleAttribute, &subrole);
  const bool secure = (role != nullptr && CFEqual(role, kAXSecureTextFieldSubrole)) ||
                      (subrole != nullptr && CFEqual(subrole, kAXSecureTextFieldSubrole));
  if (role != nullptr) {
    CFRelease(role);
  }
  if (subrole != nullptr) {
    CFRelease(subrole);
  }
  return secure;
}

}  // namespace

struct AxField::Held {
  std::unordered_map<std::uint64_t, AXUIElementRef> elements;
  ~Held() {
    for (auto& entry : elements) {
      if (entry.second != nullptr) {
        CFRelease(entry.second);
      }
    }
  }
};

AxField::AxField() : held_(std::make_unique<Held>()) {}

AxField::~AxField() = default;

Capture AxField::capture() {
  AXUIElementRef element = copy_focused();
  if (element == nullptr) {
    return Aim{AimNone{}};
  }
  if (password_field(element)) {
    CFRelease(element);
    return CapturePassword{};
  }
  Boolean settable = false;
  const bool can_read = AXUIElementIsAttributeSettable(element, kAXValueAttribute, &settable) == kAXErrorSuccess &&
                        settable;
  const FieldToken token{next_++};
  held_->elements[token.value] = element;
  return Aim{AimField{token, can_read ? ReadBack::possible : ReadBack::impossible}};
}

Still AxField::still(FieldToken token) {
  auto found = held_->elements.find(token.value);
  if (found == held_->elements.end() || found->second == nullptr) {
    return Still::moved;
  }
  AXUIElementRef element = copy_focused();
  if (element == nullptr) {
    return Still::moved;
  }
  const bool same = CFEqual(element, found->second);
  CFRelease(element);
  return same ? Still::here : Still::moved;
}

WriteOutcome AxField::write_and_read_back(FieldToken token, const PlainText& text) {
  auto found = held_->elements.find(token.value);
  if (found == held_->elements.end() || found->second == nullptr) {
    return WriteOutcome::focus_moved;
  }
  AXUIElementRef element = found->second;
  AXUIElementRef focused = copy_focused();
  if (focused == nullptr || !CFEqual(focused, element)) {
    if (focused != nullptr) {
      CFRelease(focused);
    }
    return WriteOutcome::focus_moved;
  }
  CFRelease(focused);

  CFTypeRef raw = nullptr;
  if (AXUIElementCopyAttributeValue(element, kAXValueAttribute, &raw) != kAXErrorSuccess || raw == nullptr ||
      CFGetTypeID(raw) != CFStringGetTypeID()) {
    if (raw != nullptr) {
      CFRelease(raw);
    }
    return WriteOutcome::failed;
  }
  NSString* current = (__bridge_transfer NSString*)raw;

  CFTypeRef range_ref = nullptr;
  if (AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute, &range_ref) != kAXErrorSuccess ||
      range_ref == nullptr) {
    return WriteOutcome::failed;
  }
  CFRange range{};
  const bool got_range = AXValueGetValue((AXValueRef)range_ref, kAXValueTypeCFRange, &range);
  CFRelease(range_ref);
  if (!got_range || range.location < 0 || range.length < 0 ||
      static_cast<NSUInteger>(range.location) > current.length ||
      static_cast<NSUInteger>(range.location) + static_cast<NSUInteger>(range.length) > current.length) {
    return WriteOutcome::failed;
  }

  NSString* piece = [[NSString alloc] initWithBytes:text.value().data()
                                             length:text.value().size()
                                           encoding:NSUTF8StringEncoding];
  if (piece == nil) {
    return WriteOutcome::failed;
  }
  NSMutableString* next = [current mutableCopy];
  [next insertString:piece atIndex:static_cast<NSUInteger>(range.location)];

  focused = copy_focused();
  if (focused == nullptr || !CFEqual(focused, element)) {
    if (focused != nullptr) {
      CFRelease(focused);
    }
    return WriteOutcome::focus_moved;
  }
  CFRelease(focused);

  if (AXUIElementSetAttributeValue(element, kAXValueAttribute, (__bridge CFStringRef)next) != kAXErrorSuccess) {
    return WriteOutcome::failed;
  }

  CFTypeRef after_raw = nullptr;
  if (AXUIElementCopyAttributeValue(element, kAXValueAttribute, &after_raw) != kAXErrorSuccess || after_raw == nullptr ||
      CFGetTypeID(after_raw) != CFStringGetTypeID()) {
    if (after_raw != nullptr) {
      CFRelease(after_raw);
    }
    return WriteOutcome::uncertain;
  }
  NSString* after = (__bridge_transfer NSString*)after_raw;
  if (![after isEqualToString:next]) {
    return WriteOutcome::uncertain;
  }

  CFRange kept = range;
  kept.location = range.location + static_cast<CFIndex>(piece.length);
  AXValueRef kept_value = AXValueCreate(kAXValueTypeCFRange, &kept);
  if (kept_value != nullptr) {
    AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute, kept_value);
    CFRelease(kept_value);
  }

  CFTypeRef confirm_raw = nullptr;
  if (AXUIElementCopyAttributeValue(element, kAXValueAttribute, &confirm_raw) != kAXErrorSuccess ||
      confirm_raw == nullptr || CFGetTypeID(confirm_raw) != CFStringGetTypeID()) {
    if (confirm_raw != nullptr) {
      CFRelease(confirm_raw);
    }
    return WriteOutcome::uncertain;
  }
  NSString* confirm = (__bridge_transfer NSString*)confirm_raw;
  if (![confirm isEqualToString:next]) {
    return WriteOutcome::uncertain;
  }
  return WriteOutcome::confirmed;
}

}  // namespace fala
