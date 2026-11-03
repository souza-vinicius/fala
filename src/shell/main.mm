#import <AVFoundation/AVFoundation.h>
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <AudioToolbox/AudioToolbox.h>
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

#include "fala/root.hpp"
#include "ports/disk.hpp"
#include "ports/machine.hpp"
#include "ports/pasteboard.hpp"
#include "surfaces/gate.hpp"
#include "surfaces/notch.hpp"
#include "surfaces/shortcut.hpp"
#include "surfaces/window.hpp"

#include <mach-o/dyld.h>

#include <algorithm>
#include <chrono>
#include <exception>
#include <filesystem>
#include <memory>
#include <string>

namespace {

class RunClock : public fala::Clock {
 public:
  std::function<void(const char*)> on_fault;

  void every(fala::Duration interval, std::function<void(fala::Instant)> fire) override {
    fire_ = std::move(fire);
    if (timer != nil) {
      [timer invalidate];
    }
    const double seconds = std::max(0.2, static_cast<double>(interval.count()) / 1000.0);
    timer = [NSTimer scheduledTimerWithTimeInterval:seconds
                                            repeats:YES
                                              block:^(NSTimer*) {
                                                if (!fire_) {
                                                  return;
                                                }
                                                try {
                                                  fire_(std::chrono::system_clock::now());
                                                } catch (const std::exception& error) {
                                                  if (on_fault) {
                                                    on_fault(error.what());
                                                  } else {
                                                    NSLog(@"Fala! %s", error.what());
                                                  }
                                                } catch (...) {
                                                  if (on_fault) {
                                                    on_fault("erro inesperado");
                                                  } else {
                                                    NSLog(@"Fala! erro inesperado");
                                                  }
                                                }
                                              }];
  }

 private:
  std::function<void(fala::Instant)> fire_;
  NSTimer* timer = nil;
};

std::filesystem::path executable_path() {
  char raw[4096];
  uint32_t size = sizeof raw;
  if (_NSGetExecutablePath(raw, &size) != 0) {
    return {};
  }
  return std::filesystem::weakly_canonical(raw);
}

std::filesystem::path repo_root() {
  auto dir = executable_path().parent_path();
  for (int step = 0; step < 8 && !dir.empty(); ++step) {
    if (std::filesystem::exists(dir / "docs" / "prd.md")) {
      return dir;
    }
    dir = dir.parent_path();
  }
  return {};
}

std::string remaining_label(fala::Duration left) {
  const auto minutes = std::chrono::duration_cast<std::chrono::minutes>(left).count();
  const auto hours = minutes / 60;
  const auto rest = minutes % 60;
  if (hours > 0) {
    return std::to_string(hours) + " h " + std::to_string(rest) + " min";
  }
  return std::to_string(rest) + " min";
}

NSString* key_name(fala::Key key) {
  if (key.value == kVK_RightOption) {
    return @"Option direita";
  }
  if (key.value == kVK_Option) {
    return @"Option esquerda";
  }
  if (key.value == kVK_Escape) {
    return @"Esc";
  }
  return [NSString stringWithFormat:@"tecla %llu", static_cast<unsigned long long>(key.value)];
}

bool accent_on(const fala::Accent& accent) {
  return !std::holds_alternative<fala::AccentQuiet>(accent);
}

NSScreen* notch_screen() {
  for (NSScreen* screen in NSScreen.screens) {
    if (screen.safeAreaInsets.top > 0) {
      return screen;
    }
  }
  return nil;
}

NSColor* rgb(unsigned red, unsigned green, unsigned blue, CGFloat alpha) {
  return [NSColor colorWithSRGBRed:red / 255.0 green:green / 255.0 blue:blue / 255.0 alpha:alpha];
}

NSColor* notch_color() { return rgb(0x05, 0x06, 0x07, 1); }
NSColor* cream_color() { return rgb(0xF3, 0xEE, 0xE4, 1); }
NSColor* ember_color() { return rgb(0xED, 0x6A, 0x43, 1); }
NSColor* paper_color() { return rgb(0xFA, 0xF5, 0xEA, 1); }
NSColor* ink_color() { return rgb(0x2F, 0x2A, 0x22, 1); }

NSBezierPath* bottom_round(NSRect bounds, CGFloat radius) {
  const CGFloat r = std::min(radius, std::min(bounds.size.width, bounds.size.height) / 2);
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path moveToPoint:NSMakePoint(NSMinX(bounds), NSMaxY(bounds))];
  [path lineToPoint:NSMakePoint(NSMaxX(bounds), NSMaxY(bounds))];
  [path lineToPoint:NSMakePoint(NSMaxX(bounds), NSMinY(bounds) + r)];
  [path appendBezierPathWithArcFromPoint:NSMakePoint(NSMaxX(bounds), NSMinY(bounds))
                                 toPoint:NSMakePoint(NSMaxX(bounds) - r, NSMinY(bounds))
                                  radius:r];
  [path lineToPoint:NSMakePoint(NSMinX(bounds) + r, NSMinY(bounds))];
  [path appendBezierPathWithArcFromPoint:NSMakePoint(NSMinX(bounds), NSMinY(bounds))
                                 toPoint:NSMakePoint(NSMinX(bounds), NSMinY(bounds) + r)
                                  radius:r];
  [path closePath];
  return path;
}

NSString* utf8(const char* text) {
  if (text == nullptr || text[0] == '\0') {
    return @"";
  }
  return [NSString stringWithUTF8String:text];
}

NSString* utf8s(const std::string& text) { return [NSString stringWithUTF8String:text.c_str()]; }

bool gate_visible(const fala::GateView& gate) {
  if (std::holds_alternative<fala::GateFetching>(gate) || std::holds_alternative<fala::GateFetchFailed>(gate)) {
    return true;
  }
  const auto copy = fala::paint_gate(gate);
  if (copy.control != nullptr && copy.control[0] != '\0') {
    return true;
  }
  for (const char* line : copy.lines) {
    if (line != nullptr && line[0] != '\0') {
      return true;
    }
  }
  return false;
}

const fala::Notice* notice_of(const fala::Picture& picture) {
  if (const auto* idle = std::get_if<fala::CardIdle>(&picture.card)) {
    return &idle->notice;
  }
  return nullptr;
}

NSSize card_size(const fala::Picture& picture, const fala::CardPaint& paint) {
  if (gate_visible(picture.gate)) {
    return NSMakeSize(392, 112);
  }
  if (std::holds_alternative<fala::CardListening>(picture.card)) {
    return NSMakeSize(402, 104);
  }
  if (std::holds_alternative<fala::CardWriting>(picture.card)) {
    return NSMakeSize(372, 96);
  }
  const bool clips = !picture.front.empty();
  if (paint.lens && !clips) {
    return NSMakeSize(172, 28);
  }
  if (clips) {
    return NSMakeSize(452, 214);
  }
  const fala::Notice* notice = notice_of(picture);
  if (notice != nullptr && std::holds_alternative<fala::NoticeHeld>(*notice)) {
    return NSMakeSize(424, 118);
  }
  if (notice != nullptr && std::holds_alternative<fala::NoticeDelivered>(*notice)) {
    return NSMakeSize(404, 112);
  }
  return NSMakeSize(372, 108);
}

}  // namespace

@interface NotchPanel : NSPanel
@end

@implementation NotchPanel

- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen*)screen {
  (void)screen;
  return frameRect;
}

@end

@interface NotchView : NSView
@property (nonatomic) BOOL lens;
@property (nonatomic) BOOL showBar;
@property (nonatomic) double heard;
@property (nonatomic) BOOL emberOn;
@property (nonatomic, copy) void (^onTap)(void);
@end

@implementation NotchView

- (BOOL)isOpaque {
  return NO;
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  [notch_color() setFill];
  [bottom_round(self.bounds, 11) fill];
  self.wantsLayer = YES;
  self.layer.cornerRadius = 11;
  self.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
  self.layer.masksToBounds = YES;
  if (!self.lens) {
    if (self.showBar) {
      NSRect track = NSMakeRect(20, 13, NSWidth(self.bounds) - 40, 2);
      [[NSColor colorWithWhite:1 alpha:0.10] setFill];
      [[NSBezierPath bezierPathWithRoundedRect:track xRadius:1 yRadius:1] fill];
      track.size.width *= std::clamp(self.heard, 0.0, 1.0);
      [ember_color() setFill];
      if (track.size.width > 0) {
        [[NSBezierPath bezierPathWithRoundedRect:track xRadius:1 yRadius:1] fill];
      }
    }
    return;
  }
  NSRect lens = NSMakeRect(NSMidX(self.bounds) - 2.5, NSMaxY(self.bounds) - 16, 5, 5);
  [rgb(0x17, 0x1B, 0x1E, 1) setFill];
  [[NSBezierPath bezierPathWithOvalInRect:lens] fill];
  NSRect avail = NSMakeRect(NSMidX(self.bounds) - 2.5, NSMinY(lens) - 12, 5, 5);
  [(self.emberOn ? ember_color() : [NSColor colorWithWhite:1 alpha:0.22]) setFill];
  [[NSBezierPath bezierPathWithOvalInRect:avail] fill];
}

- (NSView*)hitTest:(NSPoint)point {
  NSView* hit = [super hitTest:point];
  if (hit == nil) {
    return nil;
  }
  NSView* cursor = hit;
  while (cursor != nil && cursor != self) {
    if ([cursor isKindOfClass:NSButton.class]) {
      return hit;
    }
    cursor = cursor.superview;
  }
  return self;
}

- (void)mouseUp:(NSEvent*)event {
  (void)event;
  if (self.onTap != nil) {
    self.onTap();
  }
}

@end

@interface FalaApp : NSObject <NSApplicationDelegate, NSMenuDelegate>
@end

@implementation FalaApp {
  std::unique_ptr<fala::Machine> machine;
  std::unique_ptr<RunClock> clock;
  fala::Surfaces surfaces;
  NSPanel* card;
  NotchView* face;
  NSWindow* bandeja;
  NSStatusItem* status;
  std::set<fala::Key> listen;
  CGEventFlags lastFlags;
  BOOL menuBar;
  BOOL captureKey;
  BOOL cardPlaced;
  fala::Accent keptAccent;
  std::string keptLine;
  fala::Card lastCard;
  fala::Picture shown;
  pid_t frontPid;
  CFMachPortRef tapPort;
  BOOL recovering;
}

- (fala::Top&)top {
  return surfaces.top();
}

- (fala::Instant)now {
  return std::chrono::system_clock::now();
}

- (void)showPicture:(const fala::Picture&)picture {
  shown = picture;
  listen = picture.listen;
  lastCard = picture.card;
  const auto paint = fala::paint_card(picture);
  const std::string line = paint.line == nullptr ? "" : paint.line;
  if (!accent_on(picture.accent) && accent_on(keptAccent) && line == keptLine) {
  } else {
    keptAccent = picture.accent;
    keptLine = line;
  }
  if (paint.chime) {
    AudioServicesPlaySystemSound(1104);
  }
  [self fillCard:picture paint:paint];
  if (status != nil) {
    [self fillMenu:picture paint:paint];
  }
  if (bandeja != nil && bandeja.visible) {
    [self fillBandeja];
  }
}

- (void)logFault:(const char*)what {
  NSLog(@"Fala! %s", what != nullptr && what[0] != '\0' ? what : "erro inesperado");
}

- (void)recoverCard {
  if (recovering || surfaces.impl == nullptr) {
    return;
  }
  recovering = YES;
  try {
    [self showPicture:[self top].cancel([self now])];
  } catch (const std::exception& error) {
    [self logFault:error.what()];
  } catch (...) {
    [self logFault:"erro inesperado"];
  }
  recovering = NO;
}

- (void)attempt:(fala::Picture (^)())body {
  try {
    [self showPicture:body()];
  } catch (const std::exception& error) {
    [self logFault:error.what()];
    [self recoverCard];
  } catch (...) {
    [self logFault:"erro inesperado"];
    [self recoverCard];
  }
}

- (void)tapControl {
  const auto now = [self now];
  [self attempt:^fala::Picture {
    return fala::notch_edge([self top], fala::Edge::down, now);
  }];
  [self attempt:^fala::Picture {
    return fala::notch_edge([self top], fala::Edge::up, now + std::chrono::milliseconds(1));
  }];
  [self restoreFront];
}

- (void)colaClip:(fala::ClipId)ident {
  [self attempt:^fala::Picture {
    return fala::notch_cola([self top], ident, [self now]);
  }];
  [self restoreFront];
}

- (void)pullModel {
  [self attempt:^fala::Picture { return surfaces.gate().pull(); }];
}

- (void)openPane:(NSString*)anchor {
  NSString* url = [@"x-apple.systempreferences:com.apple.preference.security?" stringByAppendingString:anchor];
  [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:url]];
}

- (void)openBlocker:(NSString*)line {
  if ([line containsString:@"microfone"]) {
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL){}];
    return;
  }
  if ([line containsString:@"acessibilidade"]) {
    [self openPane:@"Privacy_Accessibility"];
    return;
  }
  if ([line containsString:@"monitoramento"]) {
    [self openPane:@"Privacy_ListenEvent"];
  }
}

- (NSButton*)button:(NSString*)title action:(SEL)action {
  NSButton* button = [NSButton buttonWithTitle:title target:self action:action];
  button.bordered = NO;
  button.contentTintColor = NSColor.whiteColor;
  button.font = [NSFont systemFontOfSize:13];
  button.lineBreakMode = NSLineBreakByTruncatingTail;
  return button;
}

- (void)addGate:(fala::GateView)gate toStack:(NSStackView*)stack {
  const auto copy = fala::paint_gate(gate);
  for (const char* line : copy.lines) {
    if (line == nullptr || line[0] == '\0') {
      continue;
    }
    NSButton* button = [self lineButton:[NSString stringWithUTF8String:line] action:@selector(gateLine:)];
    [stack addArrangedSubview:button];
  }
  if (copy.control != nullptr && copy.control[0] != '\0') {
    NSButton* button = [self colaButton:utf8(copy.control) action:@selector(pull:)];
    [stack addArrangedSubview:button];
  }
}

- (NSTextField*)creamLabel:(NSString*)text size:(CGFloat)size weight:(NSFontWeight)weight alpha:(CGFloat)alpha {
  NSTextField* label = [NSTextField labelWithString:text];
  label.textColor = [cream_color() colorWithAlphaComponent:alpha];
  label.font = [NSFont systemFontOfSize:size weight:weight];
  label.lineBreakMode = NSLineBreakByTruncatingTail;
  label.maximumNumberOfLines = 2;
  return label;
}

- (NSButton*)colaButton:(NSString*)title action:(SEL)action {
  NSButton* button = [NSButton buttonWithTitle:title target:self action:action];
  button.bordered = NO;
  button.wantsLayer = YES;
  button.layer.backgroundColor = cream_color().CGColor;
  button.layer.cornerRadius = 6;
  button.contentTintColor = rgb(0x18, 0x15, 0x12, 1);
  button.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightSemibold];
  button.translatesAutoresizingMaskIntoConstraints = NO;
  [button.heightAnchor constraintEqualToConstant:27].active = YES;
  return button;
}

- (NSButton*)lineButton:(NSString*)title action:(SEL)action {
  NSButton* button = [NSButton buttonWithTitle:title target:self action:action];
  button.bordered = NO;
  button.alignment = NSTextAlignmentLeft;
  button.contentTintColor = [cream_color() colorWithAlphaComponent:0.84];
  button.font = [NSFont systemFontOfSize:12.5];
  button.lineBreakMode = NSLineBreakByWordWrapping;
  [button.cell setWraps:YES];
  [button setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                         forOrientation:NSLayoutConstraintOrientationHorizontal];
  return button;
}

- (NSView*)dotView:(NSColor*)color pulse:(BOOL)pulse {
  NSView* dot = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 6, 6)];
  dot.wantsLayer = YES;
  dot.translatesAutoresizingMaskIntoConstraints = NO;
  dot.layer.backgroundColor = color.CGColor;
  dot.layer.cornerRadius = 3;
  [dot.widthAnchor constraintEqualToConstant:6].active = YES;
  [dot.heightAnchor constraintEqualToConstant:6].active = YES;
  if (pulse) {
    CAMediaTimingFunction* ease = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    CABasicAnimation* fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @1;
    fade.toValue = @0.45;
    fade.duration = 0.8;
    fade.autoreverses = YES;
    fade.repeatCount = HUGE_VALF;
    fade.timingFunction = ease;
    [dot.layer addAnimation:fade forKey:@"pulse"];
    CABasicAnimation* scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    scale.fromValue = @1;
    scale.toValue = @0.78;
    scale.duration = 0.8;
    scale.autoreverses = YES;
    scale.repeatCount = HUGE_VALF;
    scale.timingFunction = ease;
    [dot.layer addAnimation:scale forKey:@"pulseScale"];
  }
  return dot;
}

- (NSView*)typingDots {
  NSStackView* row = [[NSStackView alloc] init];
  row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
  row.spacing = 3;
  row.alignment = NSLayoutAttributeCenterY;
  NSColor* color = [cream_color() colorWithAlphaComponent:0.55];
  for (int index = 0; index < 3; ++index) {
    NSView* dot = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 4, 4)];
    dot.wantsLayer = YES;
    dot.translatesAutoresizingMaskIntoConstraints = NO;
    dot.layer.backgroundColor = color.CGColor;
    dot.layer.cornerRadius = 2;
    [dot.widthAnchor constraintEqualToConstant:4].active = YES;
    [dot.heightAnchor constraintEqualToConstant:4].active = YES;
    CABasicAnimation* bob = [CABasicAnimation animationWithKeyPath:@"opacity"];
    bob.fromValue = @0.3;
    bob.toValue = @0.95;
    bob.duration = 0.525;
    bob.autoreverses = YES;
    bob.repeatCount = HUGE_VALF;
    bob.beginTime = CACurrentMediaTime() + index * 0.14;
    bob.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [dot.layer addAnimation:bob forKey:@"typing"];
    [row addArrangedSubview:dot];
  }
  return row;
}

- (NSTextField*)titleLabel:(NSString*)text {
  NSTextField* label = [NSTextField labelWithString:text];
  label.textColor = rgb(0xF4, 0xEF, 0xE5, 1);
  label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
  label.lineBreakMode = NSLineBreakByTruncatingTail;
  [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                         forOrientation:NSLayoutConstraintOrientationHorizontal];
  return label;
}

- (NSButton*)snipButton:(NSInteger)tag {
  NSButton* button = [NSButton buttonWithTitle:@"cola" target:self action:@selector(cola:)];
  button.bordered = NO;
  button.wantsLayer = YES;
  button.tag = tag;
  button.layer.backgroundColor = NSColor.clearColor.CGColor;
  button.layer.cornerRadius = 5;
  button.layer.borderWidth = 1;
  button.layer.borderColor = [NSColor colorWithWhite:1 alpha:0.16].CGColor;
  button.contentTintColor = [cream_color() colorWithAlphaComponent:0.8];
  button.font = [NSFont systemFontOfSize:10.5 weight:NSFontWeightSemibold];
  button.translatesAutoresizingMaskIntoConstraints = NO;
  [button.heightAnchor constraintEqualToConstant:22].active = YES;
  return button;
}

- (void)fillCard:(const fala::Picture&)picture paint:(fala::CardPaint)paint {
  if (face == nil) {
    return;
  }
  const NSSize size = card_size(picture, paint);
  const bool writing = std::holds_alternative<fala::CardWriting>(picture.card);
  const bool clips = !picture.front.empty() && !paint.fits_camera_line && !writing && !gate_visible(picture.gate);
  face.lens = paint.lens && !clips && !gate_visible(picture.gate);
  face.showBar = paint.fits_camera_line;
  face.heard = paint.heard;
  face.emberOn = accent_on(keptAccent) || paint.fits_camera_line ||
                 std::holds_alternative<fala::CardWriting>(picture.card) || face.lens ||
                 gate_visible(picture.gate);
  __weak FalaApp* weak = self;
  face.onTap = ^{
    [weak tapControl];
  };
  for (NSView* subview in face.subviews.copy) {
    [subview removeFromSuperview];
  }
  if (!face.lens) {
    NSStackView* stack = [[NSStackView alloc] init];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 8;
    stack.edgeInsets = NSEdgeInsetsMake(33, 20, 13, 20);
    NSString* title = utf8(paint.line);
    if (title.length > 0) {
      NSStackView* row = [[NSStackView alloc] init];
      row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
      row.alignment = NSLayoutAttributeCenterY;
      row.spacing = 8;
      row.distribution = NSStackViewDistributionFill;
      NSColor* dot = face.emberOn ? ember_color() : rgb(0xF3, 0xEE, 0xE4, 0.34);
      [row addArrangedSubview:[self dotView:dot pulse:paint.fits_camera_line || writing]];
      [row addArrangedSubview:[self titleLabel:title]];
      NSView* spacer = [[NSView alloc] init];
      [spacer setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
      [row addArrangedSubview:spacer];
      if (writing) {
        [row addArrangedSubview:[self typingDots]];
      } else if (!paint.meta.empty()) {
        const bool remain = paint.meta.rfind("faltam", 0) == 0;
        NSTextField* meta = remain ? [self creamLabel:utf8s(paint.meta) size:11.5 weight:NSFontWeightRegular alpha:1]
                                    : [self creamLabel:utf8s(paint.meta) size:11.5 weight:NSFontWeightRegular alpha:0.54];
        if (remain) {
          meta.textColor = ember_color();
        }
        [row addArrangedSubview:meta];
      }
      [stack addArrangedSubview:row];
    } else if (gate_visible(picture.gate)) {
      [stack addArrangedSubview:[self dotView:ember_color() pulse:NO]];
    }
    NSStackView* copy = [[NSStackView alloc] init];
    copy.orientation = NSUserInterfaceLayoutOrientationVertical;
    copy.alignment = NSLayoutAttributeLeading;
    copy.spacing = 3;
    if (!paint.phrase.empty()) {
      NSTextField* line = [self creamLabel:utf8s(paint.phrase) size:12.5 weight:NSFontWeightRegular alpha:0.84];
      line.maximumNumberOfLines = 2;
      [copy addArrangedSubview:line];
    }
    if (!paint.sub.empty()) {
      [copy addArrangedSubview:[self creamLabel:utf8s(paint.sub) size:11.5 weight:NSFontWeightRegular alpha:0.47]];
    }
    const fala::Notice* notice = notice_of(picture);
    const auto* held = notice == nullptr ? nullptr : std::get_if<fala::NoticeHeld>(notice);
    if (copy.arrangedSubviews.count > 0 && held != nullptr && paint.control != nullptr && paint.control[0] != '\0' &&
        !clips) {
      NSStackView* cols = [[NSStackView alloc] init];
      cols.orientation = NSUserInterfaceLayoutOrientationHorizontal;
      cols.alignment = NSLayoutAttributeCenterY;
      cols.spacing = 13;
      [copy setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
      [cols addArrangedSubview:copy];
      NSButton* cola = [self colaButton:utf8(paint.control) action:@selector(cola:)];
      cola.tag = static_cast<NSInteger>(held->clip);
      [cols addArrangedSubview:cola];
      [stack addArrangedSubview:cols];
    } else if (copy.arrangedSubviews.count > 0) {
      [stack addArrangedSubview:copy];
    }
    if (clips) {
      NSStackView* list = [[NSStackView alloc] init];
      list.orientation = NSUserInterfaceLayoutOrientationVertical;
      list.alignment = NSLayoutAttributeLeading;
      list.spacing = 5;
      for (const auto& clip : picture.front) {
        NSStackView* row = [[NSStackView alloc] init];
        row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        row.alignment = NSLayoutAttributeCenterY;
        row.spacing = 10;
        row.edgeInsets = NSEdgeInsetsMake(7, 10, 7, 8);
        row.wantsLayer = YES;
        row.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:0.055].CGColor;
        row.layer.cornerRadius = 8;
        NSTextField* text = [self creamLabel:utf8s(clip.text.value()) size:11.5 weight:NSFontWeightRegular alpha:1];
        text.textColor = rgb(0xEC, 0xE6, 0xDA, 1);
        text.maximumNumberOfLines = 1;
        [text setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        [row addArrangedSubview:text];
        [row addArrangedSubview:[self snipButton:static_cast<NSInteger>(clip.id)]];
        [list addArrangedSubview:row];
      }
      [stack addArrangedSubview:list];
    }
    if (gate_visible(picture.gate)) {
      [self addGate:picture.gate toStack:stack];
    } else if (std::holds_alternative<fala::GateFetching>(picture.gate)) {
      [stack addArrangedSubview:[self creamLabel:@"O Fala! precisa do modelo neste Mac." size:12.5 weight:NSFontWeightRegular alpha:0.84]];
    }
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [face addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
      [stack.topAnchor constraintEqualToAnchor:face.topAnchor],
      [stack.leadingAnchor constraintEqualToAnchor:face.leadingAnchor],
      [stack.trailingAnchor constraintEqualToAnchor:face.trailingAnchor],
      [stack.bottomAnchor constraintEqualToAnchor:face.bottomAnchor],
    ]];
  }
  [self placeCard:size];
  [face setNeedsDisplay:YES];
  [card orderFrontRegardless];
}

- (void)placeCard:(NSSize)size {
  NSScreen* screen = notch_screen();
  if (screen == nil) {
    screen = NSScreen.mainScreen;
  }
  if (screen == nil || card == nil) {
    return;
  }
  const NSRect full = screen.frame;
  const NSRect frame = NSMakeRect(NSMidX(full) - size.width / 2, NSMaxY(full) - size.height, size.width, size.height);
  if (!cardPlaced) {
    [card setFrame:frame display:YES];
    cardPlaced = YES;
    return;
  }
  [NSAnimationContext runAnimationGroup:^(NSAnimationContext* context) {
    context.duration = 0.30;
    context.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.22f:0.85f:0.24f:1];
    [[card animator] setFrame:frame display:YES];
  }];
}

- (void)fillMenu:(const fala::Picture&)picture paint:(fala::CardPaint)paint {
  NSString* line = paint.lens ? @"Fala!" : utf8(paint.line);
  if (line.length == 0) {
    line = @" ";
  }
  status.button.title = line;
  NSMenu* menu = [[NSMenu alloc] init];
  menu.delegate = self;
  NSMenuItem* control = [[NSMenuItem alloc] initWithTitle:line action:@selector(tap:) keyEquivalent:@""];
  control.target = self;
  [menu addItem:control];
  if (!paint.fits_camera_line) {
    for (const auto& clip : picture.front) {
      NSMenuItem* item = [[NSMenuItem alloc] initWithTitle:[NSString stringWithUTF8String:clip.text.value().c_str()]
                                                    action:@selector(cola:)
                                             keyEquivalent:@""];
      item.target = self;
      item.tag = static_cast<NSInteger>(clip.id);
      [menu addItem:item];
    }
    const auto copy = fala::paint_gate(picture.gate);
    for (const char* text : copy.lines) {
      if (text == nullptr || text[0] == '\0') {
        continue;
      }
      NSMenuItem* item = [[NSMenuItem alloc] initWithTitle:[NSString stringWithUTF8String:text]
                                                    action:@selector(gateLine:)
                                             keyEquivalent:@""];
      item.target = self;
      [menu addItem:item];
    }
    if (copy.control != nullptr && copy.control[0] != '\0') {
      NSMenuItem* item = [[NSMenuItem alloc] initWithTitle:[NSString stringWithUTF8String:copy.control]
                                                    action:@selector(pull:)
                                             keyEquivalent:@""];
      item.target = self;
      [menu addItem:item];
    }
  }
  status.menu = menu;
}

- (void)fillBandeja {
  fala::TrayView view;
  try {
    view = fala::window_view(surfaces.window(), [self now]);
  } catch (const std::exception& error) {
    [self logFault:error.what()];
    [self recoverCard];
    return;
  } catch (...) {
    [self logFault:"erro inesperado"];
    [self recoverCard];
    return;
  }
  NSStackView* stack = [[NSStackView alloc] init];
  stack.orientation = NSUserInterfaceLayoutOrientationVertical;
  stack.alignment = NSLayoutAttributeLeading;
  stack.spacing = 0;
  stack.edgeInsets = NSEdgeInsetsMake(48, 21, 17, 21);
  NSStackView* head = [[NSStackView alloc] init];
  head.orientation = NSUserInterfaceLayoutOrientationVertical;
  head.alignment = NSLayoutAttributeLeading;
  head.spacing = 3;
  NSTextField* heading = [NSTextField labelWithString:@"Bandeja"];
  heading.textColor = rgb(0x1C, 0x1A, 0x17, 1);
  heading.font = [NSFont systemFontOfSize:20 weight:NSFontWeightSemibold];
  [head addArrangedSubview:heading];
  NSTextField* sub = [NSTextField labelWithString:@"Recortes prontos para a cola."];
  sub.textColor = rgb(0x77, 0x6E, 0x61, 1);
  sub.font = [NSFont systemFontOfSize:11];
  [head addArrangedSubview:sub];
  [stack addArrangedSubview:head];
  if (view.rows.empty()) {
    NSBox* rule = [[NSBox alloc] init];
    rule.boxType = NSBoxSeparator;
    rule.translatesAutoresizingMaskIntoConstraints = NO;
    [rule.heightAnchor constraintEqualToConstant:1].active = YES;
    NSTextField* empty = [NSTextField labelWithString:@"Bandeja vazia."];
    empty.textColor = rgb(0x4A, 0x42, 0x37, 1);
    empty.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightSemibold];
    empty.alignment = NSTextAlignmentCenter;
    NSStackView* blank = [[NSStackView alloc] init];
    blank.orientation = NSUserInterfaceLayoutOrientationVertical;
    blank.alignment = NSLayoutAttributeCenterX;
    blank.spacing = 0;
    blank.edgeInsets = NSEdgeInsetsMake(30, 0, 26, 0);
    [blank addArrangedSubview:rule];
    [blank addArrangedSubview:empty];
    [stack addArrangedSubview:blank];
  }
  const auto lines = fala::window_lines(view);
  const auto left = fala::window_remaining(view);
  for (std::size_t index = 0; index < view.rows.size(); ++index) {
    NSBox* rule = [[NSBox alloc] init];
    rule.boxType = NSBoxSeparator;
    NSStackView* words = [[NSStackView alloc] init];
    words.orientation = NSUserInterfaceLayoutOrientationVertical;
    words.alignment = NSLayoutAttributeLeading;
    words.spacing = 3;
    NSTextField* label = [NSTextField labelWithString:[NSString stringWithUTF8String:lines[index].c_str()]];
    label.textColor = ink_color();
    label.font = [NSFont systemFontOfSize:12.5];
    label.maximumNumberOfLines = 3;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    [label setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSTextField* meta = [NSTextField labelWithString:[NSString stringWithUTF8String:remaining_label(left[index]).c_str()]];
    meta.textColor = rgb(0x93, 0x88, 0x76, 1);
    meta.font = [NSFont systemFontOfSize:9.5];
    [words addArrangedSubview:label];
    [words addArrangedSubview:meta];
    NSButton* copy = [self button:@"copia" action:@selector(copyClip:)];
    copy.tag = static_cast<NSInteger>(view.rows[index].clip.id);
    copy.contentTintColor = rgb(0x8B, 0x81, 0x72, 1);
    copy.font = [NSFont systemFontOfSize:11];
    NSButton* erase = [self button:@"apaga" action:@selector(eraseClip:)];
    erase.tag = copy.tag;
    erase.contentTintColor = rgb(0x8B, 0x81, 0x72, 1);
    erase.font = [NSFont systemFontOfSize:11];
    NSStackView* row = [[NSStackView alloc] init];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 12;
    row.edgeInsets = NSEdgeInsetsMake(11, 0, 11, 0);
    [row addArrangedSubview:words];
    [row addArrangedSubview:copy];
    [row addArrangedSubview:erase];
    NSStackView* block = [[NSStackView alloc] init];
    block.orientation = NSUserInterfaceLayoutOrientationVertical;
    block.spacing = 0;
    [block addArrangedSubview:rule];
    [block addArrangedSubview:row];
    [stack addArrangedSubview:block];
  }
  NSButton* shortcut = [self button:key_name(view.shortcut) action:@selector(armShortcut:)];
  shortcut.bordered = NO;
  shortcut.wantsLayer = YES;
  shortcut.layer.backgroundColor = rgb(0xFB, 0xF7, 0xEE, 1).CGColor;
  shortcut.layer.cornerRadius = 4;
  shortcut.layer.borderWidth = 1;
  shortcut.layer.borderColor = rgb(0x34, 0x2C, 0x20, 0.14).CGColor;
  shortcut.contentTintColor = rgb(0x4B, 0x43, 0x37, 1);
  shortcut.font = [NSFont systemFontOfSize:9.5 weight:NSFontWeightMedium];
  shortcut.translatesAutoresizingMaskIntoConstraints = NO;
  [shortcut.heightAnchor constraintEqualToConstant:20].active = YES;
  NSView* capsule = [[NSView alloc] init];
  capsule.wantsLayer = YES;
  capsule.layer.backgroundColor = rgb(0xEF, 0xE7, 0xD8, 1).CGColor;
  capsule.layer.cornerRadius = 9;
  capsule.layer.borderWidth = 1;
  capsule.layer.borderColor = rgb(0x34, 0x2C, 0x20, 0.06).CGColor;
  NSStackView* shortcutRow = [[NSStackView alloc] init];
  shortcutRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
  shortcutRow.alignment = NSLayoutAttributeCenterY;
  shortcutRow.edgeInsets = NSEdgeInsetsMake(9, 11, 9, 11);
  [shortcutRow addArrangedSubview:shortcut];
  shortcutRow.translatesAutoresizingMaskIntoConstraints = NO;
  [capsule addSubview:shortcutRow];
  [NSLayoutConstraint activateConstraints:@[
    [shortcutRow.topAnchor constraintEqualToAnchor:capsule.topAnchor],
    [shortcutRow.leadingAnchor constraintEqualToAnchor:capsule.leadingAnchor],
    [shortcutRow.trailingAnchor constraintEqualToAnchor:capsule.trailingAnchor],
    [shortcutRow.bottomAnchor constraintEqualToAnchor:capsule.bottomAnchor],
    [capsule.widthAnchor constraintGreaterThanOrEqualToConstant:432],
  ]];
  NSStackView* shortcutWrap = [[NSStackView alloc] init];
  shortcutWrap.orientation = NSUserInterfaceLayoutOrientationVertical;
  shortcutWrap.edgeInsets = NSEdgeInsetsMake(13, 0, 0, 0);
  [shortcutWrap addArrangedSubview:capsule];
  [stack addArrangedSubview:shortcutWrap];
  const NSSize size = NSMakeSize(474, std::max(280.0, bandeja.contentView.bounds.size.height));
  NSScrollView* scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
  scroll.hasVerticalScroller = YES;
  scroll.drawsBackground = YES;
  scroll.backgroundColor = paper_color();
  scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  scroll.documentView = stack;
  const CGFloat body = 48 + 17 + 52 + 48 + 64.0 * (double)std::max<std::size_t>(view.rows.size(), 1);
  stack.frame = NSMakeRect(0, 0, 474, std::max(size.height, body));
  bandeja.contentView = scroll;
  if (bandeja.frame.size.width < 470 || bandeja.frame.size.width > 478) {
    [bandeja setContentSize:NSMakeSize(474, std::max(280.0, bandeja.frame.size.height))];
  }
}

- (void)showBandeja {
  if (bandeja == nil) {
    return;
  }
  [self fillBandeja];
  [bandeja makeKeyAndOrderFront:nil];
  [NSApp activate];
}

- (void)restoreFront {
  if (frontPid <= 0) {
    return;
  }
  NSRunningApplication* front = [NSRunningApplication runningApplicationWithProcessIdentifier:frontPid];
  [front activateWithOptions:NSApplicationActivateAllWindows];
}

- (void)menuWillOpen:(NSMenu*)menu {
  (void)menu;
  frontPid = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
}

- (void)tap:(id)sender {
  (void)sender;
  [self tapControl];
}

- (void)cola:(id)sender {
  [self colaClip:static_cast<fala::ClipId>([sender tag])];
}

- (void)pull:(id)sender {
  (void)sender;
  [self pullModel];
}

- (void)gateLine:(id)sender {
  NSString* title = nil;
  if ([sender isKindOfClass:NSMenuItem.class]) {
    title = [sender title];
  } else if ([sender isKindOfClass:NSButton.class]) {
    title = [sender title];
  }
  [self openBlocker:title];
}

- (void)armShortcut:(id)sender {
  (void)sender;
  captureKey = YES;
}

- (void)copyClip:(id)sender {
  try {
    fala::window_copy(surfaces.window(), static_cast<fala::ClipId>([sender tag]));
  } catch (const std::exception& error) {
    [self logFault:error.what()];
    [self recoverCard];
    return;
  } catch (...) {
    [self logFault:"erro inesperado"];
    [self recoverCard];
    return;
  }
  [self fillBandeja];
}

- (void)eraseClip:(id)sender {
  try {
    fala::window_delete(surfaces.window(), static_cast<fala::ClipId>([sender tag]), [self now]);
  } catch (const std::exception& error) {
    [self logFault:error.what()];
    [self recoverCard];
    return;
  } catch (...) {
    [self logFault:"erro inesperado"];
    [self recoverCard];
    return;
  }
  [self fillBandeja];
}

- (void)applyShortcut:(fala::Key)key {
  captureKey = NO;
  try {
    const auto view = fala::window_shortcut(surfaces.window(), key, [self now]);
    listen = view.listen;
  } catch (const std::exception& error) {
    [self logFault:error.what()];
    [self recoverCard];
    return;
  } catch (...) {
    [self logFault:"erro inesperado"];
    [self recoverCard];
    return;
  }
  [self fillBandeja];
}

- (CGEventRef)handleEvent:(CGEventRef)event type:(CGEventType)type {
  if (fala::paste_in_flight() || CGEventGetIntegerValueField(event, kCGEventSourceUserData) == fala::kPasteMark) {
    return event;
  }
  if (tapPort != nullptr && !CGEventTapIsEnabled(tapPort)) {
    CGEventTapEnable(tapPort, true);
  }
  const auto code = static_cast<std::uint64_t>(CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode));
  if (captureKey && (type == kCGEventKeyDown || type == kCGEventFlagsChanged)) {
    [self applyShortcut:fala::Key{code}];
    return event;
  }
  return [self routeKey:event type:type code:code];
}

- (CGEventRef)routeKey:(CGEventRef)event type:(CGEventType)type code:(std::uint64_t)code {
  if (type == kCGEventKeyDown && code == kVK_Escape) {
    if (!std::holds_alternative<fala::CardListening>(lastCard) && !std::holds_alternative<fala::CardWriting>(lastCard)) {
      return event;
    }
    [self attempt:^fala::Picture { return fala::tap_escape([self top], [self now]); }];
    return nil;
  }
  fala::Edge edge = fala::Edge::down;
  BOOL relevant = NO;
  if (type == kCGEventFlagsChanged) {
    relevant = YES;
    const CGEventFlags flags = CGEventGetFlags(event);
    edge = (flags & ~lastFlags) != 0 ? fala::Edge::down : fala::Edge::up;
    lastFlags = flags;
  } else if ((type == kCGEventKeyDown || type == kCGEventKeyUp) && listen.count(fala::Key{code}) != 0) {
    relevant = YES;
    edge = type == kCGEventKeyDown ? fala::Edge::down : fala::Edge::up;
  }
  if (!relevant) {
    return event;
  }
  fala::Picture picture;
  try {
    picture = fala::shortcut_edge([self top], fala::Key{code}, edge, [self now]);
    [self showPicture:picture];
  } catch (const std::exception& error) {
    [self logFault:error.what()];
    [self recoverCard];
    return event;
  } catch (...) {
    [self logFault:"erro inesperado"];
    [self recoverCard];
    return event;
  }
  if (picture.consumed) {
    return nil;
  }
  return event;
}

- (void)installTap {
  CGEventMask mask = CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp) | CGEventMaskBit(kCGEventFlagsChanged);
  tapPort = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault, mask,
                             [](CGEventTapProxy, CGEventType type, CGEventRef event, void* user) -> CGEventRef {
                               return [(__bridge FalaApp*)user handleEvent:event type:type];
                             },
                             (__bridge void*)self);
  if (tapPort == nullptr) {
    return;
  }
  CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tapPort, 0);
  CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
  CGEventTapEnable(tapPort, true);
}

- (void)applicationDidFinishLaunching:(NSNotification*)notification {
  (void)notification;
  menuBar = notch_screen() == nil;
  card = [[NotchPanel alloc] initWithContentRect:NSMakeRect(0, 0, 172, 28)
                                    styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
  card.title = @"Fala!";
  card.level = NSStatusWindowLevel;
  card.floatingPanel = YES;
  card.hidesOnDeactivate = NO;
  card.opaque = NO;
  card.backgroundColor = NSColor.clearColor;
  card.hasShadow = NO;
  NSView* host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 172, 28)];
  host.wantsLayer = YES;
  host.layer.masksToBounds = NO;
  host.layer.shadowColor = CGColorGetConstantColor(kCGColorBlack);
  host.layer.shadowOpacity = 0.30f;
  host.layer.shadowOffset = CGSizeMake(0, -9);
  host.layer.shadowRadius = 12;
  card.becomesKeyOnlyIfNeeded = YES;
  card.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary |
                            NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
  face = [[NotchView alloc] initWithFrame:host.bounds];
  face.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  face.lens = YES;
  face.emberOn = YES;
  [host addSubview:face];
  card.contentView = host;
  [self placeCard:NSMakeSize(172, 28)];
  [card orderFrontRegardless];
  if (menuBar) {
    status = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    status.button.title = @"Fala!";
  }
  bandeja = [[NSWindow alloc] initWithContentRect:NSMakeRect(240, 180, 474, 520)
                                        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                  NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
  bandeja.title = @"Bandeja";
  bandeja.titlebarAppearsTransparent = YES;
  bandeja.titleVisibility = NSWindowTitleHidden;
  bandeja.backgroundColor = paper_color();
  bandeja.releasedWhenClosed = NO;
  bandeja.contentMinSize = NSMakeSize(474, 280);
  const auto root = repo_root();
  const auto resources = executable_path().parent_path().parent_path() / "Resources";
  std::filesystem::path limits_home;
  if (!root.empty()) {
    limits_home = root;
  } else if (std::filesystem::exists(resources / "docs" / "prd.md")) {
    limits_home = resources;
  }
  if (limits_home.empty()) {
    return;
  }
  std::filesystem::current_path(limits_home);
  const auto home = std::filesystem::path(NSHomeDirectory().UTF8String);
  std::filesystem::path models = home / "Library/Application Support/Fala/modelo";
  if (!root.empty() && std::filesystem::exists(root / "proof" / "models")) {
    models = root / "proof" / "models";
  }
  std::filesystem::path binary = executable_path().parent_path() / "llama-mtmd-cli";
  if (!root.empty()) {
    const auto proof = root / "proof" / "runtime" / "llama-b12024" / "llama-mtmd-cli";
    if (std::filesystem::exists(proof)) {
      binary = proof;
    }
  }
  clock = std::make_unique<RunClock>();
  clock->on_fault = [self](const char* what) {
    [self logFault:what];
    [self recoverCard];
  };
  machine = std::make_unique<fala::Machine>(models, binary, fala::tray_directory(home),
                                           std::string(NSPasteboardNameGeneral.UTF8String));
  auto deps = machine->deps();
  deps.clock = clock.get();
  surfaces = fala::open(deps, [self](const fala::Picture& picture) { [self showPicture:picture]; });
  [self installTap];
  [self attempt:^fala::Picture { return [self top].cancel([self now]); }];
  try {
    (void)surfaces.gate().first_screen();
  } catch (const std::exception& error) {
    [self logFault:error.what()];
    [self recoverCard];
  } catch (...) {
    [self logFault:"erro inesperado"];
    [self recoverCard];
  }
}

- (BOOL)applicationShouldHandleReopen:(NSApplication*)sender hasVisibleWindows:(BOOL)flag {
  (void)sender;
  (void)flag;
  [self showBandeja];
  return NO;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication*)sender {
  (void)sender;
  return NO;
}

@end

int main() {
  @autoreleasepool {
    [NSApplication sharedApplication];
    FalaApp* app = [FalaApp new];
    NSApp.delegate = app;
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    NSMenu* bar = [[NSMenu alloc] init];
    NSMenuItem* appItem = [[NSMenuItem alloc] init];
    [bar addItem:appItem];
    NSMenu* appMenu = [[NSMenu alloc] init];
    NSMenuItem* quit = [[NSMenuItem alloc] initWithTitle:@"Encerrar Fala!" action:@selector(terminate:) keyEquivalent:@"q"];
    quit.target = NSApp;
    [appMenu addItem:quit];
    appItem.submenu = appMenu;
    NSApp.mainMenu = bar;
    [NSApp run];
  }
  return 0;
}
