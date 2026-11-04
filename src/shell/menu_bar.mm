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

NSColor* creamAlpha(CGFloat alpha) {
  return [NSColor colorWithSRGBRed:0xF3 / 255.0 green:0xEE / 255.0 blue:0xE4 / 255.0 alpha:alpha];
}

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
  if (picture.listen.empty()) {
    return @"⌥ direita";
  }
  NSString* raw = FalaKeyName(picture.listen.begin()->value);
  if ([raw isEqualToString:@"Option direita"]) {
    return @"⌥ direita";
  }
  if ([raw isEqualToString:@"Option esquerda"]) {
    return @"⌥ esquerda";
  }
  return raw;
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

- (BOOL)acceptsFirstResponder {
  return YES;
}

- (void)setPicture:(const fala::Picture&)picture {
  picture_ = picture;
  [self setNeedsDisplay:YES];
}

- (NSSize)fittedSize {
  return NSMakeSize(264, 179);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  FalaPrepare(NSGraphicsContext.currentContext.CGContext);
  FalaFill(FalaRound(self.bounds, 11), fala_ui::Hex(0x1D2023, 0.94));
  FalaStroke(FalaRound(NSInsetRect(self.bounds, 0.5, 0.5), 10.5), [NSColor colorWithWhite:1 alpha:0.09], 1);
  FalaFill(FalaRound(NSMakeRect(15, 16, 22, 22), 6), fala_ui::Cream());
  FalaDrawText(@"f", 23.59, 16.42, FalaFont(15, 400, YES, NO), fala_ui::Hex(0x1B1712), 21, 0);
  FalaDrawText(@"Fala!", 45, 12, FalaFont(13, 400, YES, NO), fala_ui::TitleInk(), 17, 0);
  FalaDrawText(phaseName(picture_), 45, 28.94, FalaFont(9.5, 400, NO, NO), creamAlpha(117.0 / 255.0), 11, 0);
  NSString* count = [NSString stringWithFormat:@"%zu de %d", picture_.tray_count, fala::kTetoClips];
  NSFont* countFont = FalaFont(9, 400, NO, YES);
  FalaDrawText(count, 215.08, 21.92, countFont, creamAlpha(102.0 / 255.0), 11, 0);
  FalaFillRect(NSMakeRect(12, 53, 240, 1), [NSColor colorWithWhite:1 alpha:0.09]);
  listenOff_ = std::holds_alternative<fala::CardListening>(picture_.card) ||
               std::holds_alternative<fala::CardWriting>(picture_.card);
  NSString* listen = @"Ouvir";
  if (std::holds_alternative<fala::CardListening>(picture_.card)) {
    listen = @"Ouvindo";
  } else if (std::holds_alternative<fala::CardWriting>(picture_.card)) {
    listen = @"Escrevendo";
  }
  pasteOff_ = picture_.tray_count == 0 && picture_.front.empty();
  const CGFloat itemAlpha = 219.0 / 255.0;
  FalaDrawText(listen, 15, 65.36, FalaFont(12, 400, NO, NO), creamAlpha(listenOff_ ? itemAlpha * 0.38 : itemAlpha), 15, 0);
  NSString* key = keyName(picture_);
  NSFont* keyFont = FalaFont(8.5, 400, NO, NO);
  const CGFloat keyTextW = FalaMeasure(key, keyFont, 0).width;
  const CGFloat keyTextX = 204.45;
  const CGFloat keyTextY = 67.86;
  const NSRect keycap = NSMakeRect(keyTextX - 7, keyTextY - 4, std::max(24.0, keyTextW + 14), 18);
  FalaFill(FalaRound(keycap, 4), [NSColor colorWithWhite:1 alpha:0.07]);
  FalaStroke(FalaRound(NSInsetRect(keycap, 0.5, 0.5), 3.5), [NSColor colorWithWhite:1 alpha:0.14], 1);
  FalaFillRect(NSMakeRect(NSMinX(keycap) + 3, NSMaxY(keycap), NSWidth(keycap) - 6, 1),
               [NSColor colorWithWhite:0 alpha:0.35]);
  FalaDrawText(key, keyTextX, keyTextY, keyFont, creamAlpha(168.0 / 255.0), 10, 0);
  FalaDrawText(@"Colar último recorte", 15, 93.86, FalaFont(12, 400, NO, NO),
               creamAlpha(pasteOff_ ? itemAlpha * 0.38 : itemAlpha), 15, 0);
  FalaDrawText(@"Abrir bandeja", 15, 120.86, FalaFont(12, 400, NO, NO), creamAlpha(itemAlpha), 15, 0);
  FalaDrawText(count, 215.08, 122.86, countFont, creamAlpha(102.0 / 255.0), 11, 0);
  FalaFillRect(NSMakeRect(12, 146, 240, 1), [NSColor colorWithWhite:1 alpha:0.09]);
  FalaDrawText(@"24 h de prazo · sem conta", 15, 157.86, FalaFont(8.5, 400, NO, NO), creamAlpha(82.0 / 255.0), 10, 0);
  FalaDrawText(keyName(picture_), 209.92, 157.86, FalaFont(8.5, 400, NO, NO), creamAlpha(82.0 / 255.0), 10, 0);
  listenHit_ = NSMakeRect(6, 58, 252, 28);
  pasteHit_ = NSMakeRect(6, 86, 252, 28);
  trayHit_ = NSMakeRect(6, 114, 252, 28);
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
    } else if (!listenOff_ && self.onListen != nil) {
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
  BOOL enabled[3] = {!listenOff_, !pasteOff_, YES};
  int order[3] = {0, 1, 2};
  int count = 0;
  int live[3];
  for (int index = 0; index < 3; ++index) {
    if (enabled[order[index]]) {
      live[count++] = order[index];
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
    if (selected_ < 0) {
      slot = down ? 0 : count - 1;
    }
  }
  selected_ = live[slot];
  [self setNeedsDisplay:YES];
}

@end

@implementation FalaStatusMarkView

- (BOOL)isFlipped {
  return YES;
}

- (NSView*)hitTest:(NSPoint)point {
  (void)point;
  return nil;
}

- (NSSize)fittedSize {
  return NSMakeSize(58, 22);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  FalaPrepare(NSGraphicsContext.currentContext.CGContext);
  FalaFill(FalaRound(NSMakeRect(5, 4, 14, 14), 4), fala_ui::Cream());
  FalaDrawText(@"f", 10.31, 3.25, FalaFont(10.5, 520, YES, NO), fala_ui::Hex(0x1C1A17), 14, 0);
  FalaDrawText(@"Fala!", 25, 4.5, FalaFont(11.5, 520, NO, NO), [NSColor colorWithSRGBRed:1 green:1 blue:1 alpha:230.0 / 255.0],
               13, 0);
}

@end

@implementation FalaDockIconView

- (BOOL)isFlipped {
  return YES;
}

- (NSSize)fittedSize {
  return NSMakeSize(42, 42);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  FalaPrepare(NSGraphicsContext.currentContext.CGContext);
  FalaFill(FalaRound(self.bounds, 10), fala_ui::Hex(0x1B1815));
  NSBezierPath* fio = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:9.5 yRadius:9.5];
  fio.lineWidth = 1;
  [[NSColor colorWithCalibratedWhite:1 alpha:0.12] setStroke];
  [fio stroke];
  [fala_ui::Ember() setFill];
  [[NSBezierPath bezierPathWithOvalInRect:NSInsetRect(NSMakeRect(30, 30, 5, 5), -0.05, -0.05)] fill];
  FalaDrawText(@"f", 19.31, 2.5, FalaFont(23, 400, YES, NO), fala_ui::Hex(0xF6F0E4), 32, 0);
}

@end
