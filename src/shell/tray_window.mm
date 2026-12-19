#import "shell/tray_window.h"

#import "shell/draw.h"
#import "shell/tokens.h"

#include "fala/limits.hpp"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <string>
#include <vector>

namespace ui = fala_ui;

namespace {

NSString* utf(const std::string& text) {
  if (text.empty()) {
    return @"";
  }
  return [NSString stringWithUTF8String:text.c_str()] ?: @"";
}

void wipe(NSRect bounds) {
  [NSColor.clearColor set];
  NSRectFillUsingOperation(bounds, NSCompositingOperationCopy);
}

void prepare() {
  if (NSGraphicsContext.currentContext.CGContext != nil) {
    FalaPrepare(NSGraphicsContext.currentContext.CGContext);
  }
}

// Há quanto tempo o recorte nasceu, na forma da bandeja.
NSString* ageText(fala::Duration remaining) {
  const auto prazo = std::chrono::duration_cast<fala::Duration>(std::chrono::hours(fala::kPrazoHours));
  auto age = prazo - remaining;
  if (age.count() < 0) {
    age = fala::Duration::zero();
  }
  const auto minutes = std::chrono::duration_cast<std::chrono::minutes>(age).count();
  if (minutes >= 60) {
    return [NSString stringWithFormat:@"há %lld h", static_cast<long long>((minutes + 30) / 60)];
  }
  if (minutes >= 1) {
    return [NSString stringWithFormat:@"há %lld min", static_cast<long long>(minutes)];
  }
  return @"agora";
}

// Quantas horas faltam, arredondado para cima: 22 h 57 min ainda é 23 h.
long long hoursLeft(fala::Duration remaining) {
  const auto minutes = std::chrono::duration_cast<std::chrono::minutes>(remaining).count();
  return std::max<long long>(1, (minutes + 59) / 60);
}

double fractionLeft(fala::Duration remaining) {
  const auto prazo = std::chrono::duration_cast<fala::Duration>(std::chrono::hours(fala::kPrazoHours));
  return std::clamp(static_cast<double>(remaining.count()) / static_cast<double>(prazo.count()), 0.0, 1.0);
}

// Com menos de 3 h, o trecho do prazo fica mais forte.
constexpr long long kSoonHours = 3;

constexpr CGFloat kHeadFull = 174;
constexpr CGFloat kHeadEmpty = 128;
constexpr CGFloat kRow = 68;
constexpr CGFloat kFoot = 58;
constexpr CGFloat kEmptyBlock = 267;

struct RowHit {
  NSRect rect{};
  std::uint64_t ident = 0;
};

}  // namespace

@implementation FalaTrayView {
  fala::TrayView tray_;
  BOOL ready_;
  NSRect close_;
  NSRect shortcut_;
  NSRect undo_;
  std::vector<RowHit> rows_;
  std::vector<RowHit> copies_;
  std::vector<RowHit> deletes_;
  NSTrackingArea* tracking_;
}

- (BOOL)isFlipped {
  return YES;
}

- (BOOL)isOpaque {
  return NO;
}

- (void)viewDidChangeEffectiveAppearance {
  [super viewDidChangeEffectiveAppearance];
  [self setNeedsDisplay:YES];
}

- (void)updateTrackingAreas {
  [super updateTrackingAreas];
  if (tracking_ != nil) {
    [self removeTrackingArea:tracking_];
  }
  tracking_ = [[NSTrackingArea alloc]
      initWithRect:NSZeroRect
           options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways |
                   NSTrackingInVisibleRect
             owner:self
          userInfo:nil];
  [self addTrackingArea:tracking_];
}

- (void)setTray:(const fala::TrayView&)tray {
  tray_ = tray;
  ready_ = YES;
  [self setNeedsDisplay:YES];
}

- (void)setHoverIdent:(uint64_t)hoverIdent {
  if (_hoverIdent == hoverIdent) {
    return;
  }
  _hoverIdent = hoverIdent;
  [self setNeedsDisplay:YES];
}

- (BOOL)empty {
  return !ready_ || tray_.rows.empty();
}

- (CGFloat)footTop {
  if ([self empty]) {
    return kHeadEmpty + kEmptyBlock;
  }
  return kHeadFull + static_cast<CGFloat>(tray_.rows.size()) * (kRow + 1);
}

- (NSSize)fittedSize {
  return NSMakeSize(ui::kTrayW, [self footTop] + kFoot);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  prepare();
  wipe(self.bounds);
  rows_.clear();
  copies_.clear();
  deletes_.clear();
  undo_ = NSZeroRect;
  const ui::Paper paper = ui::PaperFor(ui::IsDark(self));
  NSBezierPath* shape = FalaRound(self.bounds, ui::kWindowRadius);
  [NSGraphicsContext saveGraphicsState];
  [shape addClip];
  FalaFill(shape, paper.window);
  FalaTrafficLights(18, 18);
  close_ = NSMakeRect(14, 14, 20, 20);
  [self drawHead:paper];
  if ([self empty]) {
    [self drawEmpty:paper];
  } else {
    [self drawRows:paper];
  }
  [self drawFoot:paper];
  [NSGraphicsContext restoreGraphicsState];
  FalaStroke(FalaRound(NSInsetRect(self.bounds, 0.5, 0.5), ui::kWindowRadius - 0.5), paper.outline, 1);
}

- (void)drawHead:(const ui::Paper&)paper {
  NSFont* title = FalaSans(28, 700);
  FalaText(@"Bandeja", 28, 52, 32, title, paper.ink, -0.56);
  const std::size_t count = ready_ ? tray_.rows.size() : 0;
  NSFont* countFont = FalaMono(13, 500);
  NSString* total = [NSString stringWithFormat:@"%zu de %d", count, fala::kTetoClips];
  const CGFloat countTop = FalaBaselineTop(title, 52, 32, countFont, 16);
  FalaText(total, ui::kTrayW - 28 - FalaWidth(total, countFont, 0), countTop, 16, countFont, paper.count, 0);
  FalaText(@"Recortes prontos para colar.", 28, 88, 20, FalaSans(14, 400), paper.ink2, 0);
  if ([self empty]) {
    return;
  }
  const CGFloat inner = ui::kTrayW - 56;
  const CGFloat cell = (inner - 29 * 3) / 30.0;
  for (int index = 0; index < fala::kTetoClips; ++index) {
    const NSRect slot = NSMakeRect(28 + index * (cell + 3), 124, cell, 6);
    FalaFill(FalaRound(FalaSnap(slot), 2), static_cast<std::size_t>(index) < count ? paper.ink : paper.slot);
  }
  NSString* fine = [NSString stringWithFormat:@"Teto de %d recortes · prazo de %d h.", fala::kTetoClips, fala::kPrazoHours];
  FalaText(fine, 28, 138, 16, FalaMono(11.5, 400), paper.ink3, 0);
}

- (void)drawRows:(const ui::Paper&)paper {
  NSFont* textFont = FalaSans(15, 400);
  NSFont* whenFont = FalaMono(12, 400);
  NSFont* soonFont = FalaMono(12, 500);
  FalaFillRect(NSMakeRect(0, kHeadFull, ui::kTrayW, 1), paper.rule);
  for (std::size_t index = 0; index < tray_.rows.size(); ++index) {
    const auto& row = tray_.rows[index];
    const CGFloat top = kHeadFull + 1 + static_cast<CGFloat>(index) * (kRow + 1);
    const BOOL hover = self.hoverIdent != 0 && row.clip.id == self.hoverIdent;
    rows_.push_back(RowHit{NSMakeRect(0, top, ui::kTrayW, kRow), row.clip.id});
    if (hover) {
      FalaFillRect(NSMakeRect(0, top, ui::kTrayW, kRow), paper.hover);
    }
    const CGFloat rightW = hover ? 78 : 44;
    const CGFloat room = ui::kTrayW - 20 - rightW - 16 - 28;
    FalaText(FalaFit(utf(row.clip.text.value()), textFont, room, 0), 28, top + 14, 22, textFont, paper.ink, 0);
    const long long left = hoursLeft(row.remaining);
    NSString* age = ageText(row.remaining);
    NSString* expires = [NSString stringWithFormat:@"expira em %lld h", left];
    if (left < kSoonHours) {
      NSString* lead = [age stringByAppendingString:@" ·"];
      FalaText(lead, 28, top + 38, 16, whenFont, paper.ink3, 0);
      const CGFloat x = 28 + FalaWidth([lead stringByAppendingString:@" "], whenFont, 0);
      FalaText(expires, x, top + 38, 16, soonFont, paper.ink, 0);
    } else {
      FalaText([NSString stringWithFormat:@"%@ · %@", age, expires], 28, top + 38, 16, whenFont, paper.ink3, 0);
    }
    if (hover) {
      const NSRect copy = NSMakeRect(422, top + 16, 36, 36);
      const NSRect erase = NSMakeRect(464, top + 16, 36, 36);
      for (NSValue* value in @[ [NSValue valueWithRect:copy], [NSValue valueWithRect:erase] ]) {
        const NSRect button = value.rectValue;
        FalaFill(FalaRound(button, 10), paper.control);
        FalaStroke(FalaRound(NSInsetRect(button, 0.5, 0.5), 9.5), paper.border, 1);
      }
      FalaIconCopy(NSMakeRect(NSMinX(copy) + 10, NSMinY(copy) + 10, 16, 16), paper.ink, 1.5);
      FalaIconTrash(NSMakeRect(NSMinX(erase) + 10, NSMinY(erase) + 10, 16, 16), paper.ink, 1.5);
      copies_.push_back(RowHit{copy, row.clip.id});
      deletes_.push_back(RowHit{erase, row.clip.id});
    } else {
      const NSRect track = NSMakeRect(456, top + 32, 44, 4);
      FalaFill(FalaRound(track, 2), paper.track);
      const CGFloat fill = 44 * fractionLeft(row.remaining);
      if (fill > 0.5) {
        FalaFill(FalaRound(FalaSnap(NSMakeRect(456, top + 32, fill, 4)), 2), paper.ink);
      }
    }
    if (index + 1 < tray_.rows.size()) {
      FalaFillRect(NSMakeRect(0, top + kRow, ui::kTrayW, 1), paper.ruleRow);
    }
  }
}

- (void)drawEmpty:(const ui::Paper&)paper {
  FalaFillRect(NSMakeRect(0, kHeadEmpty, ui::kTrayW, 1), paper.rule);
  const CGFloat center = ui::kTrayW / 2;
  FalaFill(FalaRound(NSMakeRect(center - 28, 177, 56, 56), 16), paper.tile);
  FalaIconTray(NSMakeRect(center - 13, 192, 26, 26), paper.ink, 1.3);
  NSFont* title = FalaSans(16, 600);
  NSString* heading = @"Bandeja vazia.";
  FalaText(heading, center - FalaWidth(heading, title, 0) / 2, 247, 22, title, paper.ink, 0);
  NSFont* sub = FalaSans(13.5, 400);
  NSString* line = [NSString stringWithFormat:@"As tomadas ficam guardadas por %d h.", fala::kPrazoHours];
  FalaText(line, center - FalaWidth(line, sub, 0) / 2, 273, 20, sub, paper.ink2, 0);
  NSFont* keyFont = FalaMono(12, 500);
  NSFont* hint = FalaSans(12.5, 400);
  NSString* key = FalaKeyShort(tray_.shortcut.value);
  NSString* text = @"começa uma tomada";
  const CGFloat keyW = FalaWidth(key, keyFont, 0) + 18;
  const CGFloat rowW = keyW + 8 + FalaWidth(text, hint, 0);
  const CGFloat x = center - rowW / 2;
  [self drawKey:key at:NSMakeRect(x, 313, keyW, 26) radius:7 font:keyFont paper:paper];
  FalaText(text, x + keyW + 8, 318, 16, hint, paper.ink2, 0);
}

- (void)drawKey:(NSString*)key at:(NSRect)rect radius:(CGFloat)radius font:(NSFont*)font paper:(const ui::Paper&)paper {
  // A caixa vai ao ponto inteiro, como no Chrome. O texto segue a caixa sem arredondar.
  const NSRect box = FalaSnap(rect);
  FalaFill(FalaRound(NSOffsetRect(box, 0, 1), radius), paper.border);
  FalaFill(FalaRound(box, radius), paper.control);
  FalaStroke(FalaRound(NSInsetRect(box, 0.5, 0.5), radius - 0.5), paper.border, 1);
  const CGFloat size = font.pointSize;
  FalaText(key, NSMinX(rect) + (NSWidth(rect) - FalaWidth(key, font, 0)) / 2, NSMinY(rect) + (NSHeight(rect) - size) / 2,
           size, font, paper.ink, 0);
}

- (void)drawFoot:(const ui::Paper&)paper {
  const CGFloat top = [self footTop];
  FalaFillRect(NSMakeRect(0, top, ui::kTrayW, kFoot), paper.foot);
  FalaFillRect(NSMakeRect(0, top, ui::kTrayW, 1), paper.rule);
  const CGFloat center = top + 1 + (kFoot - 1) / 2;
  NSFont* label = FalaSans(13, 600);
  FalaText(@"Atalho", 28, center - 8, 16, label, paper.ink, 0);
  NSFont* keyFont = FalaMono(12.5, 500);
  NSString* key = FalaKeyShort(tray_.shortcut.value);
  const CGFloat keyW = FalaWidth(key, keyFont, 0) + 22;
  const CGFloat keyX = 28 + FalaWidth(@"Atalho", label, 0) + 10;
  shortcut_ = NSMakeRect(keyX, center - 15, keyW, 30);
  [self drawKey:key at:shortcut_ radius:8 font:keyFont paper:paper];
  const BOOL erased = ready_ && tray_.notice == fala::TrayNotice::erased;
  if (!erased) {
    FalaText(@"toque e segura", NSMaxX(shortcut_) + 10, center - 8, 16, FalaMono(11.5, 400), paper.ink3, 0);
  }
  if (!ready_ || tray_.notice == fala::TrayNotice::none) {
    return;
  }
  NSFont* text = FalaSans(12.5, 400);
  const CGFloat right = ui::kTrayW - 20;
  if (erased) {
    NSString* message = @"Recorte apagado.";
    NSFont* action = FalaSans(12, 600);
    const CGFloat textW = FalaWidth(message, text, 0);
    const CGFloat actionW = FalaWidth(@"Desfazer", action, 0) + 20;
    const CGFloat width = 12 + textW + 10 + actionW + 4;
    const NSRect pill = NSMakeRect(right - width, center - 15, width, 30);
    FalaFill(FalaRound(FalaSnap(pill), 15), paper.notice);
    FalaText(message, NSMinX(pill) + 12, center - 8, 16, text, paper.noticeInk, 0);
    undo_ = NSMakeRect(NSMinX(pill) + 12 + textW + 10, center - 11, actionW, 22);
    FalaFill(FalaRound(FalaSnap(undo_), 11), ui::Sinal());
    FalaText(@"Desfazer", NSMinX(undo_) + 10, NSMinY(undo_) + 5, 12, action, ui::ButtonInk(), 0);
    return;
  }
  NSString* message = @"Recorte copiado.";
  const CGFloat width = 7 + 16 + 8 + FalaWidth(message, text, 0) + 12;
  const NSRect pill = NSMakeRect(right - width, center - 15, width, 30);
  FalaFill(FalaRound(FalaSnap(pill), 15), paper.notice);
  const NSRect seal = NSMakeRect(NSMinX(pill) + 7, center - 8, 16, 16);
  [ui::Sinal() setFill];
  [[NSBezierPath bezierPathWithOvalInRect:FalaSnap(seal)] fill];
  FalaIconCheck(NSMakeRect(NSMinX(seal) + 3.5, NSMinY(seal) + 3.5, 9, 9), ui::ButtonInk(), 1.9);
  FalaText(message, NSMinX(pill) + 31, center - 8, 16, text, paper.noticeInk, 0);
}

- (void)mouseMoved:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  uint64_t hover = 0;
  for (const auto& hit : rows_) {
    if (NSPointInRect(point, hit.rect)) {
      hover = hit.ident;
    }
  }
  self.hoverIdent = hover;
}

- (void)mouseExited:(NSEvent*)event {
  (void)event;
  self.hoverIdent = 0;
}

- (void)mouseDown:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  if (point.y <= 48 && !NSPointInRect(point, close_)) {
    [self.window performWindowDragWithEvent:event];
  }
}

- (void)mouseUp:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  if (NSPointInRect(point, close_) && self.onClose != nil) {
    self.onClose();
    return;
  }
  if (NSPointInRect(point, undo_) && self.onUndo != nil) {
    self.onUndo();
    return;
  }
  if (NSPointInRect(point, shortcut_) && self.onShortcut != nil) {
    self.onShortcut();
    return;
  }
  for (const auto& hit : copies_) {
    if (NSPointInRect(point, hit.rect) && self.onCopy != nil) {
      self.onCopy(hit.ident);
      return;
    }
  }
  for (const auto& hit : deletes_) {
    if (NSPointInRect(point, hit.rect) && self.onDelete != nil) {
      self.onDelete(hit.ident);
      return;
    }
  }
}

@end
