#import "shell/menu_bar.h"

#import "shell/draw.h"

#include <algorithm>
#import "shell/tokens.h"
#import "surfaces/notch.hpp"

#import <Carbon/Carbon.h>

#include "fala/limits.hpp"

@implementation FalaMenuBar {
  NSStatusItem* item_;
}

- (instancetype)initWithItem:(NSStatusItem*)item {
  self = [super init];
  if (self != nil) {
    item_ = item;
  }
  return self;
}

- (void)applyPicture:(const fala::Picture&)picture target:(id)target {
  (void)picture;
  (void)target;
  if (item_ == nil) {
    return;
  }
  item_.menu = nil;
  item_.button.title = @"";
}

- (void)menuWillOpen:(NSMenu*)menu {
  (void)menu;
  if (self.onOpen != nil) {
    self.onOpen();
  }
}

@end

namespace {

NSString* phaseName(const fala::Picture& picture) {
  if (std::holds_alternative<fala::CardListening>(picture.card)) {
    return @"Ouvindo";
  }
  if (std::holds_alternative<fala::CardWriting>(picture.card)) {
    return @"Escrevendo";
  }
  if (const auto* idle = std::get_if<fala::CardIdle>(&picture.card)) {
    if (std::holds_alternative<fala::NoticeDelivered>(idle->notice)) {
      return @"Entregue";
    }
    if (std::holds_alternative<fala::NoticeHeld>(idle->notice) ||
        std::holds_alternative<fala::NoticeColaDidNotEnter>(idle->notice)) {
      return @"Guardada";
    }
    if (std::holds_alternative<fala::NoticeDiscarded>(idle->notice)) {
      return @"Descartada";
    }
    if (std::holds_alternative<fala::NoticePassword>(idle->notice)) {
      return @"Sem tomada";
    }
    if (!picture.front.empty()) {
      return @"Recortes";
    }
  }
  return @"Pronto";
}

NSString* keyName(const fala::Picture& picture) {
  if (picture.listen.empty() || picture.listen.count(fala::Key{kVK_RightOption}) != 0) {
    return FalaKeyShort(kVK_RightOption);
  }
  return FalaKeyShort(picture.listen.begin()->value);
}

}  // namespace


namespace {

void prepareMenu() {
  if (NSGraphicsContext.currentContext.CGContext != nil) {
    FalaPrepare(NSGraphicsContext.currentContext.CGContext);
  }
}

}  // namespace

@implementation FalaMenuPanelView {
  fala::Picture picture_;
  NSRect listenHit_;
  NSRect pasteHit_;
  NSRect trayHit_;
  BOOL listenOff_;
  BOOL pasteOff_;
  NSInteger selected_;
}

- (BOOL)isFlipped {
  return YES;
}

- (BOOL)isOpaque {
  return NO;
}

- (BOOL)acceptsFirstResponder {
  return YES;
}

- (void)setPicture:(const fala::Picture&)picture {
  picture_ = picture;
  listenOff_ = std::holds_alternative<fala::CardListening>(picture_.card) ||
               std::holds_alternative<fala::CardWriting>(picture_.card);
  pasteOff_ = picture_.tray_count == 0 && picture_.front.empty();
  [self keepSelection];
  [self setNeedsDisplay:YES];
}

- (void)keepSelection {
  const BOOL enabled[3] = {!listenOff_, !pasteOff_, YES};
  if (selected_ >= 0 && selected_ < 3 && enabled[selected_]) {
    return;
  }
  for (NSInteger index = 0; index < 3; ++index) {
    if (enabled[index]) {
      selected_ = index;
      return;
    }
  }
}

- (NSSize)fittedSize {
  return NSMakeSize(fala_ui::kMenuW, 216);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  prepareMenu();
  [NSColor.clearColor set];
  NSRectFillUsingOperation(self.bounds, NSCompositingOperationCopy);
  FalaFill(FalaRound(self.bounds, fala_ui::kMenuRadius), fala_ui::MenuGround());
  const CGFloat width = NSWidth(self.bounds);
  FalaText(@"Fala!", 16, 16, 18, FalaSans(14, 700), fala_ui::CardInk(), 0);
  NSFont* stateFont = FalaSans(12, 400);
  NSString* phase = phaseName(picture_);
  const CGFloat phaseX = width - 16 - FalaWidth(phase, stateFont, 0);
  [fala_ui::Sinal() setFill];
  [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(phaseX - 13, 21.5, 7, 7)] fill];
  FalaText(phase, phaseX, 17, 16, stateFont, fala_ui::CardInk2(), 0);
  NSString* count = [NSString stringWithFormat:@"%zu de %d", picture_.tray_count, fala::kTetoClips];
  FalaText(count, 16, 36, 16, FalaMono(11.5, 400), fala_ui::CardInk4(), 0);
  FalaFillRect(NSMakeRect(10, 64, width - 20, 1), fala_ui::CardRule());
  NSString* listen = @"Ouvir";
  if (std::holds_alternative<fala::CardListening>(picture_.card)) {
    listen = @"Ouvindo";
  } else if (std::holds_alternative<fala::CardWriting>(picture_.card)) {
    listen = @"Escrevendo";
  }
  NSString* titles[3] = {listen, @"Colar último recorte", @"Abrir bandeja"};
  const BOOL off[3] = {listenOff_, pasteOff_, NO};
  NSRect* hits[3] = {&listenHit_, &pasteHit_, &trayHit_};
  NSFont* itemFont = FalaSans(13, 500);
  for (int index = 0; index < 3; ++index) {
    const NSRect item = NSMakeRect(6, 69 + index * 36, width - 12, 34);
    *hits[index] = item;
    if (index == selected_ && !off[index]) {
      FalaFill(FalaRound(item, 8), fala_ui::White(0.10));
    }
    NSColor* ink = off[index] ? fala_ui::White(0.38) : fala_ui::CardInk();
    FalaText(titles[index], 16, NSMinY(item) + 10.5, 13, itemFont, ink, 0);
    if (index == 0) {
      NSString* key = keyName(picture_);
      FalaCardKey(key, NSMaxX(item) - 10 - FalaCardKeyWidth(key, 6), NSMinY(item) + 7, 6, fala_ui::CardKey(),
                  fala_ui::CardInk());
    }
  }
  FalaFillRect(NSMakeRect(10, 179, width - 20, 1), fala_ui::CardRule());
  NSString* foot = [NSString stringWithFormat:@"%d h de prazo · sem conta", fala::kPrazoHours];
  FalaText(foot, 16, 188, 16, FalaSans(11.5, 400), fala_ui::CardInk4(), 0);
}

- (void)mouseUp:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  if (NSPointInRect(point, listenHit_) && !listenOff_ && self.onListen != nil) {
    self.onListen();
    return;
  }
  if (NSPointInRect(point, pasteHit_) && !pasteOff_ && self.onPaste != nil) {
    self.onPaste();
    return;
  }
  if (NSPointInRect(point, trayHit_) && self.onTray != nil) {
    self.onTray();
  }
}

- (void)keyDown:(NSEvent*)event {
  const unsigned short code = event.keyCode;
  if (code == kVK_Return || code == kVK_ANSI_KeypadEnter) {
    if (selected_ == 1 && !pasteOff_ && self.onPaste != nil) {
      self.onPaste();
    } else if (selected_ == 2 && self.onTray != nil) {
      self.onTray();
    } else if (selected_ == 0 && !listenOff_ && self.onListen != nil) {
      self.onListen();
    }
    return;
  }
  if (code == kVK_Escape) {
    if (self.onClose != nil) {
      self.onClose();
    }
    return;
  }
  const BOOL down = code == kVK_DownArrow;
  const BOOL up = code == kVK_UpArrow;
  const BOOL home = code == kVK_Home;
  const BOOL end = code == kVK_End;
  if (!down && !up && !home && !end) {
    return;
  }
  const BOOL enabled[3] = {!listenOff_, !pasteOff_, YES};
  int live[3];
  int count = 0;
  for (int index = 0; index < 3; ++index) {
    if (enabled[index]) {
      live[count++] = index;
    }
  }
  if (count == 0) {
    return;
  }
  int slot = 0;
  if (home) {
    slot = 0;
  } else if (end) {
    slot = count - 1;
  } else {
    int current = 0;
    for (int index = 0; index < count; ++index) {
      if (live[index] == selected_) {
        current = index;
      }
    }
    slot = down ? (current + 1) % count : (current - 1 + count) % count;
  }
  selected_ = live[slot];
  [self setNeedsDisplay:YES];
}

@end

@implementation FalaStatusMarkView

- (BOOL)isFlipped {
  return YES;
}

- (BOOL)isOpaque {
  return NO;
}

- (NSView*)hitTest:(NSPoint)point {
  (void)point;
  return nil;
}

- (void)viewDidChangeEffectiveAppearance {
  [super viewDidChangeEffectiveAppearance];
  [self setNeedsDisplay:YES];
}

- (void)setLook:(FalaMarkLook)look {
  if (_look == look) {
    return;
  }
  _look = look;
  [self setNeedsDisplay:YES];
}

- (NSSize)fittedSize {
  return NSMakeSize(29, 22);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  prepareMenu();
  [NSColor.clearColor set];
  NSRectFillUsingOperation(self.bounds, NSCompositingOperationCopy);
  const NSSize size = [self fittedSize];
  const NSRect pill = FalaSnap(NSMakeRect((NSWidth(self.bounds) - size.width) / 2, (NSHeight(self.bounds) - size.height) / 2,
                                          size.width, size.height));
  const fala_ui::Paper paper = fala_ui::PaperFor(fala_ui::IsDark(self));
  NSColor* bars = paper.item;
  NSColor* excl = paper.item;
  if (self.look == FalaMarkTake) {
    FalaFill(FalaRound(pill, 5), fala_ui::Hex(0x161616));
    bars = fala_ui::Sinal();
    excl = fala_ui::CardInk();
  } else if (self.look == FalaMarkOpen) {
    FalaFill(FalaRound(pill, 5), fala_ui::IsDark(self) ? fala_ui::White(0.16) : fala_ui::Srgb(0, 0, 0, 0.12));
  }
  const CGFloat heights[5] = {6, 12, 8, 8, 2};
  // A marca de 2 pt é pequena demais para a comparação de pixels: entra no inventário peça por peça.
  FalaMark(pill, 2, 2, 1, 1, heights, bars, excl, "marca");
}

@end

@implementation FalaDockIconView

- (BOOL)isFlipped {
  return YES;
}

- (BOOL)isOpaque {
  return NO;
}

- (NSSize)fittedSize {
  return NSMakeSize(128, 128);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  prepareMenu();
  [NSColor.clearColor set];
  NSRectFillUsingOperation(self.bounds, NSCompositingOperationCopy);
  const CGFloat scale = NSWidth(self.bounds) / 128.0;
  FalaFill(FalaRound(self.bounds, 29 * scale), fala_ui::ButtonInk());
  const CGFloat heights[5] = {30 * scale, 59 * scale, 39 * scale, 42 * scale, 10 * scale};
  FalaMark(self.bounds, 10 * scale, 7 * scale, 5 * scale, 7 * scale, heights, fala_ui::Sinal(), fala_ui::CardInk());
}

@end
