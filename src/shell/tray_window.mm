#import "shell/tray_window.h"

#import "shell/draw.h"
#import "shell/tokens.h"

#include "fala/limits.hpp"

#include <chrono>
#include <cmath>
#include <string>
#include <vector>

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

NSString* ageText(fala::Duration remaining) {
  const auto prazo = std::chrono::duration_cast<fala::Duration>(std::chrono::hours(fala::kPrazoHours));
  auto age = prazo - remaining;
  if (age.count() < 0) {
    age = fala::Duration::zero();
  }
  const auto minutes = std::chrono::duration_cast<std::chrono::minutes>(age).count();
  NSString* when = @"agora";
  if (minutes >= 60) {
    const auto hours = (minutes + 30) / 60;
    when = [NSString stringWithFormat:@"há %lld h", static_cast<long long>(hours)];
  } else if (minutes >= 1) {
    when = [NSString stringWithFormat:@"há %lld min", static_cast<long long>(minutes)];
  }
  return [NSString stringWithFormat:@"%@ · expira em %d h", when, fala::kPrazoHours];
}

struct TrayMetrics {
  CGFloat barY = 0;
  CGFloat fineY = 0;
  CGFloat height = 0;
  BOOL empty = YES;
};

CGFloat toastExtra(fala::TrayNotice notice) {
  if (notice == fala::TrayNotice::copied) {
    return 34;
  }
  if (notice == fala::TrayNotice::erased) {
    return 38;
  }
  return 0;
}

TrayMetrics metrics(NSUInteger rows, fala::TrayNotice notice) {
  TrayMetrics out;
  out.empty = rows == 0;
  const CGFloat headBottom = 57 + 23.2 + 3 + 16.5;
  CGFloat contentEnd = 0;
  if (rows == 0) {
    contentEnd = headBottom + 18 + 89;
  } else {
    contentEnd = headBottom + 9 + static_cast<CGFloat>(rows) * 54.5;
  }
  out.barY = contentEnd + 13 + toastExtra(notice);
  out.fineY = out.barY + 46 + 10;
  out.height = std::lround(out.fineY + 11 + 17 + 1);
  return out;
}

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
  std::vector<RowHit> copies_;
  std::vector<RowHit> deletes_;
}

- (BOOL)isFlipped {
  return YES;
}

- (BOOL)isOpaque {
  return NO;
}

- (void)setTray:(const fala::TrayView&)tray {
  tray_ = tray;
  ready_ = YES;
  [self setNeedsDisplay:YES];
}

- (NSSize)fittedSize {
  const auto rows = ready_ ? tray_.rows.size() : 0;
  const auto notice = ready_ ? tray_.notice : fala::TrayNotice::none;
  return NSMakeSize(fala_ui::kTrayW, metrics(rows, notice).height);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  prepare();
  wipe(self.bounds);
  copies_.clear();
  deletes_.clear();
  undo_ = NSZeroRect;
  const auto notice = ready_ ? tray_.notice : fala::TrayNotice::none;
  const TrayMetrics box = metrics(ready_ ? tray_.rows.size() : 0, notice);
  close_ = FalaDrawChrome(self.bounds, @"BANDEJA");
  NSFont* heading = FalaFont(20, 650, NO, NO);
  FalaDrawText(@"Bandeja", 22, 57, heading, fala_ui::Heading(), 23.2, -0.36);
  FalaDrawText(@"Recortes prontos para colar.", 22, 84.19, FalaFont(11, 400, NO, NO), fala_ui::TraySub(), 16.5, 0);
  [self drawChips];
  if (box.empty) {
    [self drawEmpty];
  } else {
    [self drawRows];
  }
  [self drawToast:box.barY];
  [self drawShortcut:box.barY];
  NSFont* fineFont = FalaFont(9.5, 400, NO, NO);
  NSString* fine = [NSString stringWithFormat:@"Teto de %d recortes · prazo de %d h.", fala::kTetoClips, fala::kPrazoHours];
  const CGFloat fineW = FalaMeasure(fine, fineFont, 0).width;
  FalaDrawText(fine, NSMidX(self.bounds) - fineW / 2, box.fineY, fineFont, fala_ui::FineInk(), 11, 0);
}

- (void)drawChips {
  NSFont* font = FalaFont(9.5, 400, NO, YES);
  const auto count = ready_ ? tray_.rows.size() : 0;
  NSString* texts[] = {
      [NSString stringWithFormat:@"%zu de %d", count, fala::kTetoClips],
      [NSString stringWithFormat:@"%d h", fala::kPrazoHours],
  };
  CGFloat right = NSWidth(self.bounds) - 22;
  for (int index = 1; index >= 0; --index) {
    const CGFloat width = std::ceil(FalaMeasure(texts[index], font, 0).width + 16);
    right -= width;
    const NSRect chip = NSMakeRect(right, 59, width, 21);
    FalaFill(FalaRound(chip, 5), fala_ui::ChipFill());
    FalaDrawCentered(texts[index], chip, font, fala_ui::ChipInk(), 0);
    right -= 5;
  }
}

- (void)drawEmpty {
  const CGFloat y = 57 + 23.2 + 3 + 16.5 + 18;
  FalaFillRect(NSMakeRect(22, y, NSWidth(self.bounds) - 44, 1), fala_ui::PaperLine());
  NSFont* title = FalaFont(12.5, 600, NO, NO);
  NSString* heading = @"Bandeja vazia.";
  const CGFloat titleW = FalaMeasure(heading, title, 0).width;
  FalaDrawText(heading, NSMidX(self.bounds) - titleW / 2, y + 1 + 30, title, fala_ui::EmptyTitle(), 15, 0);
  NSFont* sub = FalaFont(10.5, 400, NO, NO);
  NSString* line = [NSString stringWithFormat:@"As tomadas ficam guardadas por %d h.", fala::kPrazoHours];
  const CGFloat subW = FalaMeasure(line, sub, 0).width;
  FalaDrawText(line, NSMidX(self.bounds) - subW / 2, y + 1 + 30 + 15 + 5, sub, fala_ui::EmptySub(), 12, 0);
}

- (void)drawRows {
  NSFont* textFont = FalaFont(12.5, 400, NO, NO);
  NSFont* metaFont = FalaFont(9.5, 400, NO, YES);
  const CGFloat listTop = 57 + 23.2 + 3 + 16.5 + 9;
  for (std::size_t index = 0; index < tray_.rows.size(); ++index) {
    const CGFloat y = listTop + static_cast<CGFloat>(index) * 54.5;
    FalaFillRect(NSMakeRect(22, y, NSWidth(self.bounds) - 44, 1), fala_ui::PaperLine());
    const auto& row = tray_.rows[index];
    // O passo 54,5 põe as linhas ímpares 1 px abaixo do texto do Chrome e a meta 1 px acima.
    const CGFloat odd = index % 2 == 1 ? 0.5 : 0.0;
    FalaDrawText(utf(row.clip.text.value()), 22, y + 12.5 - odd, textFont, fala_ui::TrayText(), 17.5, 0);
    FalaDrawText(ageText(row.remaining), 22, y + 32.0 + odd, metaFont, fala_ui::TrayMeta(), 11, 0);
    const CGFloat buttonY = y + (54.5 - 27) / 2;
    const NSRect copy = NSMakeRect(NSWidth(self.bounds) - 22 - 55, buttonY, 27, 27);
    const NSRect erase = NSMakeRect(NSMaxX(copy) + 1, buttonY, 27, 27);
    FalaCopyIcon(copy);
    FalaTrashIcon(erase);
    copies_.push_back(RowHit{copy, row.clip.id});
    deletes_.push_back(RowHit{erase, row.clip.id});
  }
}

- (void)drawToast:(CGFloat)barY {
  if (tray_.notice == fala::TrayNotice::none) {
    return;
  }
  const BOOL erased = tray_.notice == fala::TrayNotice::erased;
  const CGFloat extra = erased ? 38 : 34;
  const CGFloat textY = barY - extra + (erased ? 4 : 2);
  const NSRect toast = NSMakeRect(22, textY - 7, NSWidth(self.bounds) - 44, erased ? 30 : 26);
  FalaFill(FalaRound(toast, 7), fala_ui::Hex(0x26221B));
  NSFont* font = FalaFont(10.5, 400, NO, NO);
  NSString* text = erased ? @"Recorte apagado." : @"Recorte copiado.";
  FalaDrawText(text, 32, textY, font, fala_ui::Hex(0xF2ECDF), 12, 0);
  if (!erased) {
    return;
  }
  NSFont* action = FalaFont(10.5, 600, NO, NO);
  FalaDrawText(@"Desfazer", 391.17, textY, action, fala_ui::EmberStrong(), 12, 0);
  undo_ = NSMakeRect(385, textY - 4, 70, 20);
}

- (void)drawShortcut:(CGFloat)barY {
  const NSRect bar = NSMakeRect(22, barY, NSWidth(self.bounds) - 44, 46);
  FalaFill(FalaRound(bar, 9), fala_ui::ShortcutBar());
  FalaStroke(FalaRound(NSInsetRect(bar, 0.5, 0.5), 8.5), [NSColor colorWithSRGBRed:0x34 / 255.0 green:0x2C / 255.0 blue:0x20 / 255.0 alpha:0.06],
             1);
  NSFont* labelFont = FalaFont(11, 400, NO, NO);
  FalaDrawText(@"Atalho", 34, barY + 16, labelFont, fala_ui::ChipInk(), 13, 0);
  NSString* name = FalaKeyName(tray_.shortcut.value);
  if ([name isEqualToString:@"Option direita"]) {
    name = @"⌥ direita";
  } else if ([name isEqualToString:@"Option esquerda"]) {
    name = @"⌥ esquerda";
  }
  NSFont* keyFont = FalaFont(9.5, 400, NO, NO);
  const CGFloat keyW = std::max(26.0, std::ceil(FalaMeasure(name, keyFont, 0).width + 12));
  shortcut_ = NSMakeRect(77.3, barY + 12.5, keyW, 20);
  FalaFill(FalaRound(shortcut_, 4), fala_ui::Keycap());
  FalaStroke(FalaRound(NSInsetRect(shortcut_, 0.5, 0.5), 3.5),
             [NSColor colorWithSRGBRed:0x34 / 255.0 green:0x2C / 255.0 blue:0x20 / 255.0 alpha:0.14], 1);
  FalaDrawText(name, 83.3, barY + 17.5, keyFont, fala_ui::KeyInk(), 11, 0);
  const NSRect seg = NSMakeRect(332.92, barY + 12, 107, 26);
  FalaFill(FalaRound(seg, 6), [NSColor colorWithSRGBRed:0x34 / 255.0 green:0x2C / 255.0 blue:0x20 / 255.0 alpha:0.09]);
  const NSRect pressed = NSMakeRect(382.42, barY + 14, 53.5, 22);
  FalaFill(FalaRound(pressed, 4), fala_ui::Keycap());
  FalaDrawText(@"Toque", 343.92, barY + 16.5, FalaFont(10, 400, NO, NO), fala_ui::ChipInk(), 12, 0);
  FalaDrawText(@"Segura", 393.42, barY + 16.5, FalaFont(10, 600, NO, NO), fala_ui::Hex(0x2B261F), 12, 0);
}

- (void)mouseDown:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  if (point.y <= 38 && point.x > 64) {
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
