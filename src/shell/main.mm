#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <AudioToolbox/AudioToolbox.h>
#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

#include "fala/limits.hpp"
#include "fala/root.hpp"
#include "ports/disk.hpp"
#include "ports/permissions.hpp"
#include "ports/machine.hpp"
#include "ports/pasteboard.hpp"
#include "shell/card_view.h"
#include "shell/draw.h"
#include "shell/menu_bar.h"
#include "shell/tokens.h"
#include "shell/tray_window.h"
#include "surfaces/gate.hpp"
#include "surfaces/notch.hpp"
#include "surfaces/shortcut.hpp"
#include "surfaces/window.hpp"

extern "C" void fala_log_line(const char* line);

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

NSScreen* notchScreen() {
  for (NSScreen* screen in NSScreen.screens) {
    if (screen.safeAreaInsets.top > 0) {
      return screen;
    }
  }
  return nil;
}

struct NotchSpan {
  CGFloat width = 0;
  CGFloat height = 0;
};

NotchSpan notchSpan(NSScreen* screen) {
  NotchSpan span;
  if (screen == nil || screen.safeAreaInsets.top <= 0) {
    return span;
  }
  span.height = screen.safeAreaInsets.top;
  const NSRect left = screen.auxiliaryTopLeftArea;
  const NSRect right = screen.auxiliaryTopRightArea;
  span.width = NSMinX(right) - NSMaxX(left);
  if (span.width < 40) {
    span.width = NSWidth(screen.frame) - NSWidth(left) - NSWidth(right);
  }
  return span;
}

bool idleCard(const fala::Picture& picture) {
  const auto* idle = std::get_if<fala::CardIdle>(&picture.card);
  return idle != nullptr && std::holds_alternative<fala::NoticeNone>(idle->notice) && picture.front.empty();
}

bool snippetCard(const fala::Picture& picture) {
  const auto* idle = std::get_if<fala::CardIdle>(&picture.card);
  return idle != nullptr && std::holds_alternative<fala::NoticeNone>(idle->notice) && !picture.front.empty();
}

bool inputMonitoringMissing(const fala::Picture& picture) {
  const auto* blocked = std::get_if<fala::GateBlocked>(&picture.gate);
  return blocked != nullptr && blocked->missing.count(fala::Blocker::input_monitoring) != 0;
}

std::string permissionGap(const fala::Picture& picture) {
  const auto* blocked = std::get_if<fala::GateBlocked>(&picture.gate);
  std::string line;
  auto add = [&](fala::Blocker blocker, const char* name) {
    if (blocked == nullptr || blocked->missing.count(blocker) == 0) {
      return;
    }
    if (!line.empty()) {
      line += ", ";
    }
    line += name;
  };
  add(fala::Blocker::microphone, "microfone");
  add(fala::Blocker::accessibility, "acessibilidade");
  add(fala::Blocker::input_monitoring, "monitoramento de entrada");
  return line;
}

bool shortcutReady(const fala::Picture& picture) {
  const auto* blocked = std::get_if<fala::GateBlocked>(&picture.gate);
  if (blocked == nullptr) {
    return true;
  }
  return blocked->missing.count(fala::Blocker::accessibility) == 0 &&
         blocked->missing.count(fala::Blocker::input_monitoring) == 0;
}

NSBezierPath* shadowPath(NSRect bounds, CGFloat radius) {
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

}  // namespace

@interface NotchPanel : NSPanel
@end

@implementation NotchPanel

- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen*)screen {
  (void)screen;
  return frameRect;
}

@end

@interface FalaTrayWindow : NSWindow
@end

@implementation FalaTrayWindow

- (BOOL)canBecomeKeyWindow {
  return YES;
}

- (BOOL)canBecomeMainWindow {
  return YES;
}

@end

@interface FalaPaperPanel : NSPanel
@end

@implementation FalaPaperPanel

- (BOOL)canBecomeKeyWindow {
  return YES;
}

- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen*)screen {
  (void)screen;
  return frameRect;
}

@end

@interface FalaFlashPanel : NSPanel
@end

@implementation FalaFlashPanel

- (BOOL)canBecomeKeyWindow {
  return NO;
}

- (BOOL)canBecomeMainWindow {
  return NO;
}

@end

@interface FalaFlashView : NSView
@property(nonatomic) CGFloat cover;
@end

@implementation FalaFlashView

- (BOOL)isFlipped {
  return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  NSColor* ink = [NSColor colorWithSRGBRed:237.0 / 255.0 green:106.0 / 255.0 blue:67.0 / 255.0 alpha:self.cover];
  FalaFill(FalaRound(self.bounds, 2), ink);
}

@end

@interface FalaApp : NSObject <NSApplicationDelegate>
@end

@implementation FalaApp {
  std::unique_ptr<fala::Machine> machine;
  std::unique_ptr<RunClock> clock;
  fala::Surfaces surfaces;
  NSPanel* card;
  NSView* host;
  FalaCardView* face;
  NSPanel* gatePanel;
  FalaGateView* gate;
  NSWindow* bandeja;
  FalaTrayView* tray;
  NSStatusItem* status;
  FalaMenuBar* menus;
  FalaStatusMarkView* mark;
  NSPanel* hudPanel;
  FalaHudView* hud;
  NSPanel* menuPanel;
  FalaMenuPanelView* menuFace;
  BOOL menuOpen;
  NSPanel* flashPanel;
  FalaFlashView* flash;
  NSTimer* flashTimer;
  NSTimeInterval flashBegan;
  std::uint64_t flashedClip;
  std::set<fala::Key> listen;
  CGEventFlags lastFlags;
  BOOL menuBar;
  BOOL captureKey;
  BOOL cardPlaced;
  fala::Card lastCard;
  fala::Picture shown;
  pid_t frontPid;
  CFMachPortRef tapPort;
  BOOL recovering;
  BOOL permissionsSeen;
  std::string permissionsListed;
  BOOL awaitingSettings;
  BOOL offerReopen;
  NSTimer* pastedTimer;
  NSTimer* trayTimer;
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
  if (picture.chime) {
    AudioServicesPlaySystemSound(1104);
  }
  [pastedTimer invalidate];
  pastedTimer = nil;
  face.pastedIdent = 0;
  const NotchSpan span = notchSpan(notchScreen());
  face.contentShift = span.height > fala_ui::kIdleH ? span.height - fala_ui::kIdleH : 0;
  [face setPicture:picture];
  NSSize size = [face fittedSize];
  if (idleCard(picture) && span.width >= 40 && span.height > 0) {
    size = NSMakeSize(span.width, span.height);
  }
  [self layoutShell:size];
  if (menus != nil) {
    [menus applyPicture:picture target:self];
  }
  const std::string faltam = permissionGap(picture);
  if (!permissionsSeen || faltam != permissionsListed) {
    if (permissionsSeen || !faltam.empty()) {
      const std::string line = std::string("Fala! permissões: faltam ") + faltam;
      fala_log_line(line.c_str());
    }
    permissionsListed = faltam;
    permissionsSeen = YES;
  }
  if (shortcutReady(picture) && tapPort == nullptr) {
    [self installTap];
  }
  if (!inputMonitoringMissing(picture)) {
    offerReopen = NO;
  }
  if (gate != nil) {
    gate.offersReopen = offerReopen && inputMonitoringMissing(picture);
  }
  [gate setPicture:picture];
  if ([gate showsGate]) {
    [self placeGate:[gate fittedSize]];
    [gatePanel orderFrontRegardless];
  } else if (gatePanel != nil) {
    [gatePanel orderOut:nil];
  }
  if (bandeja != nil && bandeja.visible) {
    [self fillBandeja];
  }
  [self flashDelivered:picture];
}

- (void)flashDelivered:(const fala::Picture&)picture {
  const auto* idle = std::get_if<fala::CardIdle>(&picture.card);
  if (idle == nullptr) {
    return;
  }
  const auto* delivered = std::get_if<fala::NoticeDelivered>(&idle->notice);
  if (delivered == nullptr || machine == nullptr) {
    return;
  }
  if (flashedClip == delivered->clip) {
    return;
  }
  const auto bounds = machine->field.inserted_bounds();
  if (!bounds.has_value() || bounds->width <= 0 || bounds->height <= 0) {
    return;
  }
  flashedClip = delivered->clip;
  if (flashPanel == nil) {
    flash = [[FalaFlashView alloc] initWithFrame:NSZeroRect];
    flashPanel = [[FalaFlashPanel alloc] initWithContentRect:NSZeroRect
                                                   styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    flashPanel.opaque = NO;
    flashPanel.backgroundColor = NSColor.clearColor;
    flashPanel.hasShadow = NO;
    flashPanel.level = NSStatusWindowLevel;
    flashPanel.hidesOnDeactivate = NO;
    flashPanel.ignoresMouseEvents = YES;
    flashPanel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    flashPanel.contentView = flash;
  }
  flash.frame = NSMakeRect(0, 0, bounds->width, bounds->height);
  [flashPanel setFrame:NSMakeRect(bounds->x, bounds->y, bounds->width, bounds->height) display:NO];
  flashBegan = NSDate.timeIntervalSinceReferenceDate;
  flash.cover = static_cast<CGFloat>(fala::insertion_flash_alpha(0));
  [flash setNeedsDisplay:YES];
  [flashPanel orderFrontRegardless];
  [flashTimer invalidate];
  flashTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 / 60.0
                                                target:self
                                              selector:@selector(tickFlash)
                                              userInfo:nil
                                               repeats:YES];
}

- (void)tickFlash {
  const double elapsed = NSDate.timeIntervalSinceReferenceDate - flashBegan;
  flash.cover = static_cast<CGFloat>(fala::insertion_flash_alpha(elapsed));
  [flash setNeedsDisplay:YES];
  if (elapsed >= 1.9) {
    [flashTimer invalidate];
    flashTimer = nil;
    [flashPanel orderOut:nil];
  }
}

- (BOOL)hudWanted {
  if (std::holds_alternative<fala::CardListening>(shown.card) || std::holds_alternative<fala::CardWriting>(shown.card)) {
    return YES;
  }
  if (const auto* idle = std::get_if<fala::CardIdle>(&shown.card)) {
    return !std::holds_alternative<fala::NoticeNone>(idle->notice);
  }
  return NO;
}

- (void)placeHud {
  if (hud == nil || hudPanel == nil) {
    return;
  }
  NSScreen* screen = status.button.window.screen;
  if (screen == nil) {
    screen = NSScreen.mainScreen;
  }
  if (screen == nil) {
    return;
  }
  const NSSize size = [hud fittedSize];
  hud.frame = NSMakeRect(0, 0, size.width, size.height);
  const CGFloat bar = NSMaxY(screen.frame) - NSMaxY(screen.visibleFrame);
  const CGFloat x = NSMaxX(screen.frame) - 16 - size.width;
  const CGFloat y = NSMaxY(screen.frame) - bar - 10 - size.height;
  [hudPanel setFrame:NSMakeRect(x, y, size.width, size.height) display:YES];
}

- (void)placeMenu {
  if (menuPanel == nil || status.button == nil || status.button.window == nil) {
    return;
  }
  const NSRect button = status.button.window.frame;
  const NSSize size = [menuFace fittedSize];
  const CGFloat x = NSMaxX(button) - size.width;
  const CGFloat y = NSMinY(button) - 4 - size.height;
  menuFace.frame = NSMakeRect(0, 0, size.width, size.height);
  [menuPanel setFrame:NSMakeRect(x, y, size.width, size.height) display:YES];
}

- (void)layoutShell:(NSSize)cardSize {
  const BOOL notch = notchScreen() != nil;
  menuBar = !notch;
  if (status != nil) {
    status.visible = !notch;
  }
  if (notch) {
    menuOpen = NO;
    [menuPanel orderOut:nil];
    [hudPanel orderOut:nil];
    [self placeCard:cardSize];
    [card orderFrontRegardless];
    return;
  }
  [card orderOut:nil];
  [menuFace setPicture:shown];
  [hud setPicture:shown];
  if (menuOpen) {
    [self placeMenu];
    [menuPanel orderFrontRegardless];
    [hudPanel orderOut:nil];
    return;
  }
  [menuPanel orderOut:nil];
  if ([self hudWanted]) {
    [self placeHud];
    [hudPanel orderFrontRegardless];
  } else if (hudPanel != nil) {
    [hudPanel orderOut:nil];
  }
}

- (void)toggleMenu:(id)sender {
  (void)sender;
  if (notchScreen() != nil) {
    return;
  }
  menuOpen = !menuOpen;
  [self layoutShell:[face fittedSize]];
}

- (void)closeMenu {
  if (!menuOpen) {
    return;
  }
  menuOpen = NO;
  [self layoutShell:[face fittedSize]];
}

- (void)screensChanged:(NSNotification*)note {
  (void)note;
  if (card == nil) {
    return;
  }
  [self layoutShell:[face fittedSize]];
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
  if (!snippetCard(shown)) {
    return;
  }
  face.pastedIdent = ident;
  [face setNeedsDisplay:YES];
  __weak FalaApp* weak = self;
  pastedTimer = [NSTimer scheduledTimerWithTimeInterval:fala_ui::kPastedSeconds
                                                repeats:NO
                                                  block:^(NSTimer*) {
                                                    FalaApp* strong = weak;
                                                    if (strong == nil) {
                                                      return;
                                                    }
                                                    strong->face.pastedIdent = 0;
                                                    [strong->face setNeedsDisplay:YES];
                                                    strong->pastedTimer = nil;
                                                  }];
}

- (void)pullModel {
  [self attempt:^fala::Picture { return surfaces.gate().pull(); }];
}

- (void)gateAction {
  if (std::holds_alternative<fala::GateReady>(shown.gate)) {
    [self attempt:^fala::Picture { return surfaces.gate().begin(); }];
    return;
  }
  const auto* blocked = std::get_if<fala::GateBlocked>(&shown.gate);
  if (blocked != nullptr && blocked->missing.count(fala::Blocker::model) == 0) {
    [self attempt:^fala::Picture { return surfaces.gate().begin(); }];
    return;
  }
  [self pullModel];
}

- (void)reopenFala {
  NSURL* url = NSBundle.mainBundle.bundleURL;
  if (url == nil) {
    return;
  }
  const pid_t current = NSProcessInfo.processInfo.processIdentifier;
  NSWorkspaceOpenConfiguration* config = [NSWorkspaceOpenConfiguration configuration];
  config.createsNewApplicationInstance = YES;
  [NSWorkspace.sharedWorkspace openApplicationAtURL:url
                                      configuration:config
                                  completionHandler:^(NSRunningApplication* app, NSError*) {
                                    if (app == nil || app.processIdentifier == current) {
                                      return;
                                    }
                                    dispatch_async(dispatch_get_main_queue(), ^{
                                      [NSApp terminate:nil];
                                    });
                                  }];
}

- (void)showReopenOffer {
  if (gate == nil) {
    return;
  }
  const BOOL show = offerReopen && inputMonitoringMissing(shown);
  if (gate.offersReopen == show) {
    return;
  }
  gate.offersReopen = show;
  [gate setNeedsDisplay:YES];
  if ([gate showsGate]) {
    [self placeGate:[gate fittedSize]];
  }
}

- (void)openBlocker:(fala::Blocker)blocker {
  const auto* blocked = std::get_if<fala::GateBlocked>(&shown.gate);
  const bool missing = blocked != nullptr && blocked->missing.count(blocker) != 0;
  bool opened = false;
  if (!missing) {
    fala::reveal_permission(blocker);
    opened = blocker != fala::Blocker::model;
  } else {
    switch (blocker) {
      case fala::Blocker::microphone:
        opened = fala::request_microphone();
        break;
      case fala::Blocker::accessibility:
        opened = fala::request_accessibility();
        break;
      case fala::Blocker::input_monitoring:
        opened = fala::request_input_monitoring();
        break;
      case fala::Blocker::model:
        return;
    }
  }
  if (opened) {
    awaitingSettings = YES;
  }
}

- (void)placeCard:(NSSize)size {
  NSScreen* screen = notchScreen();
  if (screen == nil) {
    screen = NSScreen.mainScreen;
  }
  if (screen == nil || card == nil) {
    return;
  }
  const NSRect full = screen.frame;
  const NSRect frame = NSMakeRect(NSMidX(full) - size.width / 2, NSMaxY(full) - size.height, size.width, size.height);
  host.layer.shadowPath = shadowPath(NSMakeRect(0, 0, size.width, size.height), fala_ui::kCardRadius).CGPath;
  if (!cardPlaced) {
    [card setFrame:frame display:YES];
    cardPlaced = YES;
    return;
  }
  [NSAnimationContext runAnimationGroup:^(NSAnimationContext* context) {
    context.duration = fala_ui::kTransition;
    context.timingFunction = [CAMediaTimingFunction functionWithControlPoints:fala_ui::kEaseX1:fala_ui::kEaseY1
                                                                              :fala_ui::kEaseX2:fala_ui::kEaseY2];
    [[card animator] setFrame:frame display:YES];
  }];
}

- (void)placeGate:(NSSize)size {
  if (gatePanel == nil || gate == nil) {
    return;
  }
  NSScreen* screen = notchScreen();
  if (screen == nil) {
    screen = NSScreen.mainScreen;
  }
  if (screen == nil) {
    return;
  }
  CGFloat top = NSMaxY(screen.frame) - 80;
  if (card != nil) {
    top = NSMinY(card.frame) - 12;
  }
  const NSRect frame = NSMakeRect(NSMidX(screen.frame) - size.width / 2, top - size.height, size.width, size.height);
  gate.frame = NSMakeRect(0, 0, size.width, size.height);
  [gatePanel setFrame:frame display:YES];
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
  [tray setTray:view];
  const NSSize size = [tray fittedSize];
  tray.frame = NSMakeRect(0, 0, size.width, size.height);
  NSRect frame = bandeja.frame;
  frame.size = size;
  [bandeja setFrame:frame display:YES];
}

- (void)closeGate {
  [gatePanel orderOut:nil];
}

- (void)armTray:(NSTimeInterval)seconds commit:(BOOL)commit {
  [trayTimer invalidate];
  __weak FalaApp* weak = self;
  trayTimer = [NSTimer scheduledTimerWithTimeInterval:seconds
                                              repeats:NO
                                                block:^(NSTimer*) {
                                                  if (commit) {
                                                    [weak commitErase];
                                                  } else {
                                                    [weak fillBandeja];
                                                  }
                                                }];
}

- (void)commitErase {
  [trayTimer invalidate];
  trayTimer = nil;
  try {
    fala::window_commit_delete(surfaces.window(), [self now]);
  } catch (const std::exception& error) {
    [self logFault:error.what()];
    [self recoverCard];
    return;
  } catch (...) {
    [self logFault:"erro inesperado"];
    [self recoverCard];
    return;
  }
  if (bandeja.isVisible) {
    [self fillBandeja];
  }
}

- (void)undoErase {
  [trayTimer invalidate];
  trayTimer = nil;
  try {
    fala::window_undo(surfaces.window(), [self now]);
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

- (void)closeBandeja {
  [trayTimer invalidate];
  trayTimer = nil;
  try {
    fala::window_commit_delete(surfaces.window(), [self now]);
  } catch (const std::exception& error) {
    [self logFault:error.what()];
  } catch (...) {
    [self logFault:"erro inesperado"];
  }
  [bandeja orderOut:nil];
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

- (void)rememberFront {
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
  if (![sender isKindOfClass:NSMenuItem.class] || [sender tag] < 0) {
    return;
  }
  [self openBlocker:static_cast<fala::Blocker>([sender tag])];
}

- (void)armShortcut:(id)sender {
  (void)sender;
  captureKey = YES;
}

- (void)copyClip:(uint64_t)ident {
  try {
    fala::window_copy(surfaces.window(), ident);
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
  [self armTray:std::chrono::duration<double>(fala::Limits{}.copied()).count() commit:NO];
}

- (void)eraseClip:(uint64_t)ident {
  try {
    fala::window_delete(surfaces.window(), ident, [self now]);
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
  [self armTray:std::chrono::duration<double>(fala::Limits{}.undo()).count() commit:YES];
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
  if (menuOpen && type == kCGEventKeyDown && menuFace != nil) {
    const auto key = static_cast<CGKeyCode>(code);
    if (key == kVK_Escape || key == kVK_UpArrow || key == kVK_DownArrow || key == kVK_Home || key == kVK_End ||
        key == kVK_Return || key == kVK_ANSI_KeypadEnter) {
      NSEvent* cocoa = [NSEvent eventWithCGEvent:event];
      if (cocoa != nil) {
        [menuFace keyDown:cocoa];
      }
      return nil;
    }
  }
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
  fala_log_line("Fala! Option direita pronta");
}

- (void)applicationDidFinishLaunching:(NSNotification*)notification {
  (void)notification;
  menuBar = notchScreen() == nil;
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
  host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 172, 28)];
  host.wantsLayer = YES;
  host.layer.masksToBounds = NO;
  host.layer.shadowColor = CGColorGetConstantColor(kCGColorBlack);
  host.layer.shadowOpacity = static_cast<float>(fala_ui::kShadowAlpha);
  host.layer.shadowOffset = CGSizeMake(0, -fala_ui::kShadowY);
  host.layer.shadowRadius = 12;
  card.becomesKeyOnlyIfNeeded = YES;
  card.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary |
                            NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
  face = [[FalaCardView alloc] initWithFrame:host.bounds];
  face.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  __weak FalaApp* weak = self;
  face.onTap = ^{
    [weak tapControl];
  };
  face.onCola = ^(uint64_t ident) {
    [weak colaClip:ident];
  };
  [host addSubview:face];
  card.contentView = host;
  [self placeCard:NSMakeSize(172, 28)];
  [card orderFrontRegardless];

  gate = [[FalaGateView alloc] initWithFrame:NSMakeRect(0, 0, 374, 243)];
  gate.onPull = ^{
    [weak gateAction];
  };
  gate.onLine = ^(fala::Blocker blocker) {
    [weak openBlocker:blocker];
  };
  gate.onClose = ^{
    [weak closeGate];
  };
  gate.onReopen = ^{
    [weak reopenFala];
  };
  gatePanel = [[FalaPaperPanel alloc] initWithContentRect:gate.frame
                                                styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
  gatePanel.opaque = NO;
  gatePanel.backgroundColor = NSColor.clearColor;
  gatePanel.hasShadow = YES;
  gatePanel.level = NSFloatingWindowLevel;
  gatePanel.hidesOnDeactivate = NO;
  gatePanel.becomesKeyOnlyIfNeeded = YES;
  gatePanel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
  gate.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  gatePanel.contentView = gate;

  status = [NSStatusBar.systemStatusBar statusItemWithLength:58];
  status.button.title = @"";
  status.visible = notchScreen() == nil;
  mark = [[FalaStatusMarkView alloc] initWithFrame:NSMakeRect(0, 0, 58, 22)];
  [status.button addSubview:mark];
  status.button.target = self;
  status.button.action = @selector(toggleMenu:);
  menus = [[FalaMenuBar alloc] initWithItem:status];
  hud = [[FalaHudView alloc] initWithFrame:NSMakeRect(0, 0, 238, 67)];
  hud.onRetry = ^{
    [weak tapControl];
  };
  hud.onCola = ^(uint64_t ident) {
    [weak colaClip:ident];
  };
  hudPanel = [[FalaPaperPanel alloc] initWithContentRect:hud.frame
                                               styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
  hudPanel.opaque = NO;
  hudPanel.backgroundColor = NSColor.clearColor;
  hudPanel.hasShadow = YES;
  hudPanel.level = NSStatusWindowLevel;
  hudPanel.hidesOnDeactivate = NO;
  hudPanel.ignoresMouseEvents = NO;
  hudPanel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
  hudPanel.contentView = hud;
  menuFace = [[FalaMenuPanelView alloc] initWithFrame:NSMakeRect(0, 0, 264, 179)];
  menuFace.onListen = ^{
    [weak closeMenu];
    [weak tapControl];
  };
  menuFace.onPaste = ^{
    FalaApp* app = weak;
    if (app == nil || app->shown.front.empty()) {
      return;
    }
    [app colaClip:app->shown.front.front().id];
  };
  menuFace.onTray = ^{
    [weak closeMenu];
    [weak showBandeja];
  };
  menuFace.onClose = ^{
    [weak closeMenu];
  };
  menuPanel = [[FalaPaperPanel alloc] initWithContentRect:menuFace.frame
                                                styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
  menuPanel.opaque = NO;
  menuPanel.backgroundColor = NSColor.clearColor;
  menuPanel.hasShadow = YES;
  menuPanel.level = NSStatusWindowLevel;
  menuPanel.hidesOnDeactivate = NO;
  menuPanel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
  menuPanel.contentView = menuFace;
  [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
                                        handler:^(NSEvent*) {
                                          [weak closeMenu];
                                        }];
  [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
                                        handler:^NSEvent*(NSEvent* event) {
                                          if (menuOpen && event.window != menuPanel && event.window != status.button.window) {
                                            [weak closeMenu];
                                          }
                                          return event;
                                        }];

  bandeja = [[FalaTrayWindow alloc] initWithContentRect:NSMakeRect(240, 180, 474, 305)
                                              styleMask:NSWindowStyleMaskBorderless
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
  bandeja.title = @"Bandeja";
  bandeja.opaque = NO;
  bandeja.backgroundColor = NSColor.clearColor;
  bandeja.hasShadow = YES;
  bandeja.releasedWhenClosed = NO;
  tray = [[FalaTrayView alloc] initWithFrame:NSMakeRect(0, 0, 474, 305)];
  tray.onCopy = ^(uint64_t ident) {
    [weak copyClip:ident];
  };
  tray.onDelete = ^(uint64_t ident) {
    [weak eraseClip:ident];
  };
  tray.onUndo = ^{
    [weak undoErase];
  };
  tray.onShortcut = ^{
    [weak armShortcut:nil];
  };
  tray.onClose = ^{
    [weak closeBandeja];
  };
  bandeja.contentView = tray;

  const auto home = std::filesystem::path(NSHomeDirectory().UTF8String);
  const auto models = fala::model_directory(home);
  clock = std::make_unique<RunClock>();
  clock->on_fault = [self](const char* what) {
    [self logFault:what];
    [self recoverCard];
  };
  machine = std::make_unique<fala::Machine>(models, fala::tray_directory(home), std::string(NSPasteboardNameGeneral.UTF8String));
  auto deps = machine->deps();
  deps.clock = clock.get();
  surfaces = fala::open(deps, [self](const fala::Picture& picture) { [self showPicture:picture]; });
  [NSNotificationCenter.defaultCenter addObserver:self
                                         selector:@selector(becameActive:)
                                             name:NSApplicationDidBecomeActiveNotification
                                           object:NSApp];
  [NSNotificationCenter.defaultCenter addObserver:self
                                         selector:@selector(screensChanged:)
                                             name:NSApplicationDidChangeScreenParametersNotification
                                           object:nil];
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

- (void)applicationWillTerminate:(NSNotification*)notification {
  (void)notification;
  if (machine) {
    machine->models.cancel();
    machine->speech.shutdown();
  }
}

- (void)becameActive:(NSNotification*)notification {
  (void)notification;
  if (surfaces.impl == nullptr) {
    return;
  }
  [self attempt:^fala::Picture { return surfaces.gate().recheck(); }];
  if (!awaitingSettings) {
    return;
  }
  awaitingSettings = NO;
  if (!inputMonitoringMissing(shown)) {
    return;
  }
  offerReopen = YES;
  [self showReopenOffer];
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
