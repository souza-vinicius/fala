#import "ports/field.hpp"

#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/Foundation.h>

#include <unistd.h>

#include <algorithm>
#include <unordered_map>

namespace fala {
namespace {

// O app focado vem do elemento do sistema. Quando essa leitura falha, o app da frente responde.
// No macOS 26 a leitura do sistema devolveu -25200 e -25204 com o TextEdit na frente, enquanto o
// próprio TextEdit devolvia o campo focado.
AXUIElementRef copy_focused_app() {
  AXUIElementRef system = AXUIElementCreateSystemWide();
  AXUIElementRef app = nullptr;
  const AXError error = AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute, (CFTypeRef*)&app);
  CFRelease(system);
  if (error == kAXErrorSuccess && app != nullptr) {
    return app;
  }
  if (app != nullptr) {
    CFRelease(app);
  }
  NSRunningApplication* front = NSWorkspace.sharedWorkspace.frontmostApplication;
  if (front == nil) {
    return nullptr;
  }
  return AXUIElementCreateApplication(front.processIdentifier);
}

AXUIElementRef copy_focused() {
  AXUIElementRef app = copy_focused_app();
  if (app == nullptr) {
    return nullptr;
  }
  AXError error = kAXErrorSuccess;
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

std::optional<FieldRect> bounds_for(AXUIElementRef element, CFRange range) {
  AXValueRef range_value = AXValueCreate(kAXValueTypeCFRange, &range);
  if (range_value == nullptr) {
    return std::nullopt;
  }
  CFTypeRef raw = nullptr;
  const AXError error =
      AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute, range_value, &raw);
  CFRelease(range_value);
  if (error != kAXErrorSuccess || raw == nullptr) {
    if (raw != nullptr) {
      CFRelease(raw);
    }
    return std::nullopt;
  }
  CGRect ax{};
  const bool got = CFGetTypeID(raw) == AXValueGetTypeID() && AXValueGetValue((AXValueRef)raw, kAXValueTypeCGRect, &ax);
  CFRelease(raw);
  if (!got || ax.size.width <= 0 || ax.size.height <= 0) {
    return std::nullopt;
  }
  CGFloat primary_top = 0;
  BOOL found = NO;
  for (NSScreen* screen in NSScreen.screens) {
    if (NSMinX(screen.frame) == 0 && NSMinY(screen.frame) == 0) {
      primary_top = NSMaxY(screen.frame);
      found = YES;
      break;
    }
  }
  if (!found) {
    for (NSScreen* screen in NSScreen.screens) {
      primary_top = std::max(primary_top, NSMaxY(screen.frame));
    }
  }
  FieldRect rect;
  rect.x = ax.origin.x;
  rect.y = primary_top - ax.origin.y - ax.size.height;
  rect.width = ax.size.width;
  rect.height = ax.size.height;
  return rect;
}

NSString* piece_of(const PlainText& text) {
  return [[NSString alloc] initWithBytes:text.value().data() length:text.value().size() encoding:NSUTF8StringEncoding];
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

void AxField::prepare_insertion(FieldToken token, const PlainText& text) {
  inserted_.reset();
  pending_ = {};
  auto found = held_->elements.find(token.value);
  if (found == held_->elements.end() || found->second == nullptr) {
    return;
  }
  NSString* piece = piece_of(text);
  if (piece == nil || piece.length == 0) {
    return;
  }
  CFTypeRef range_ref = nullptr;
  if (AXUIElementCopyAttributeValue(found->second, kAXSelectedTextRangeAttribute, &range_ref) != kAXErrorSuccess ||
      range_ref == nullptr) {
    return;
  }
  CFRange range{};
  const bool got_range = AXValueGetValue((AXValueRef)range_ref, kAXValueTypeCFRange, &range);
  CFRelease(range_ref);
  if (!got_range || range.location < 0) {
    return;
  }
  pending_.token = token.value;
  pending_.location = range.location;
  pending_.length = static_cast<long>(piece.length);
  pending_.armed = true;
}

void AxField::finish_insertion(bool entered) {
  if (!entered || !pending_.armed) {
    inserted_.reset();
    pending_ = {};
    return;
  }
  auto found = held_->elements.find(pending_.token);
  const CFRange range{pending_.location, pending_.length};
  pending_ = {};
  if (found == held_->elements.end() || found->second == nullptr) {
    inserted_.reset();
    return;
  }
  inserted_ = bounds_for(found->second, range);
}

std::optional<FieldRect> AxField::inserted_bounds() const { return inserted_; }

WriteOutcome AxField::write_and_read_back(FieldToken token, const PlainText& text) {
  inserted_.reset();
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
  inserted_ = bounds_for(element, CFRange{range.location, static_cast<CFIndex>(piece.length)});
  return WriteOutcome::confirmed;
}

}  // namespace fala
