#import "shell/menu_bar.h"

#import "shell/draw.h"

#include <algorithm>
#include <vector>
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

// Um painel só para o item da barra, com qualquer clique: a tomada, o que aparece na tela, o modelo e sair.
// As linhas que ligam e desligam mudam o próprio nome. Os números seguem docs/referencia/sinal.html.
namespace {

enum class Row { listen, paste, unfold, tray, surface, model, quit };

struct MenuRow {
  Row row;
  NSRect rect;
  BOOL off;
};

constexpr CGFloat kPad = 6;
constexpr CGFloat kHeadH = 40;
constexpr CGFloat kRuleH = 9;
constexpr CGFloat kRowH = 34;
constexpr CGFloat kRowTallH = 44;
constexpr CGFloat kRowGap = 2;
constexpr CGFloat kFootH = 28;

}  // namespace

@implementation FalaMenuPanelView {
  fala::Picture picture_;
  std::vector<MenuRow> rows_;
  BOOL taking_;
  BOOL writing_;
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
  writing_ = std::holds_alternative<fala::CardWriting>(picture_.card);
  taking_ = writing_ || std::holds_alternative<fala::CardListening>(picture_.card);
  pasteOff_ = taking_ || picture_.front.empty();
  [self layoutRows];
  [self keepSelection];
  [self setNeedsDisplay:YES];
}

- (void)setFolded:(BOOL)folded {
  _folded = folded;
  [self layoutRows];
  [self keepSelection];
  [self setNeedsDisplay:YES];
}

- (void)setTrayOpen:(BOOL)trayOpen {
  _trayOpen = trayOpen;
  [self setNeedsDisplay:YES];
}

- (void)setSurfaceHidden:(BOOL)surfaceHidden {
  _surfaceHidden = surfaceHidden;
  [self setNeedsDisplay:YES];
}

- (BOOL)showsPreview {
  return !picture_.front.empty();
}

// Monta as linhas de cima para baixo, com as réguas entre os grupos.
- (void)layoutRows {
  rows_.clear();
  const CGFloat width = fala_ui::kMenuW;
  CGFloat y = kPad + kHeadH + kRuleH;
  auto add = [&](Row row, CGFloat height, BOOL off) {
    rows_.push_back(MenuRow{row, NSMakeRect(kPad, y, width - 2 * kPad, height), off});
    y += height + kRowGap;
  };
  add(Row::listen, kRowH, writing_);
  add(Row::paste, [self showsPreview] ? kRowTallH : kRowH, pasteOff_);
  y += kRuleH - kRowGap;
  if (self.folded) {
    add(Row::unfold, kRowH, NO);
  }
  add(Row::tray, kRowH, NO);
  add(Row::surface, kRowH, NO);
  y += kRuleH - kRowGap;
  add(Row::model, kRowH, NO);
  y += kRuleH - kRowGap;
  add(Row::quit, kRowH, NO);
}

- (CGFloat)rowsBottom {
  return rows_.empty() ? kPad + kHeadH : NSMaxY(rows_.back().rect);
}

- (void)keepSelection {
  const NSInteger count = static_cast<NSInteger>(rows_.size());
  if (selected_ >= 0 && selected_ < count && !rows_[static_cast<size_t>(selected_)].off) {
    return;
  }
  for (NSInteger index = 0; index < count; ++index) {
    if (!rows_[static_cast<size_t>(index)].off) {
      selected_ = index;
      return;
    }
  }
}

- (NSSize)fittedSize {
  return NSMakeSize(fala_ui::kMenuW, [self rowsBottom] + kRuleH + kFootH + kPad);
}

- (NSString*)titleOf:(Row)row {
  switch (row) {
    case Row::listen:
      if (std::holds_alternative<fala::CardListening>(picture_.card)) {
        return @"Ouvindo";
      }
      return writing_ ? @"Escrevendo" : @"Ouvir";
    case Row::paste:
      return @"Colar último recorte";
    case Row::unfold:
      return @"Descer o notch";
    case Row::tray:
      return self.trayOpen ? @"Fechar bandeja" : @"Abrir bandeja";
    case Row::surface:
      return self.surfaceHidden ? @"Mostrar notch/HUD" : @"Ocultar notch/HUD";
    case Row::model:
      return @"Modelo";
    case Row::quit:
      return @"Encerrar Fala!";
  }
  return @"";
}

- (void)drawRule:(CGFloat)top {
  FalaFillRect(NSMakeRect(kPad + 4, top + 4, fala_ui::kMenuW - 2 * kPad - 8, 1), fala_ui::CardRule());
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  prepareMenu();
  [NSColor.clearColor set];
  NSRectFillUsingOperation(self.bounds, NSCompositingOperationCopy);
  FalaFill(FalaRound(self.bounds, fala_ui::kMenuRadius), fala_ui::MenuGround());
  const CGFloat width = NSWidth(self.bounds);
  // Cabeça: Fala! e o estado, numa linha só.
  FalaText(@"Fala!", kPad + 10, kPad + 11, 18, FalaSans(14, 700), fala_ui::CardInk(), 0);
  NSFont* stateFont = FalaSans(12, 400);
  NSString* phase = phaseName(picture_);
  const CGFloat phaseX = width - kPad - 10 - FalaWidth(phase, stateFont, 0);
  [fala_ui::Sinal() setFill];
  [[NSBezierPath bezierPathWithOvalInRect:FalaSnap(NSMakeRect(phaseX - 13, kPad + 16.5, 7, 7))] fill];
  FalaText(phase, phaseX, kPad + 12, 16, stateFont, fala_ui::CardInk2(), 0);
  [self drawRule:kPad + kHeadH];

  NSFont* itemFont = FalaSans(13, 500);
  NSFont* subFont = FalaSans(11.5, 400);
  NSFont* monoFont = FalaMono(11.5, 400);
  Row previous = rows_.empty() ? Row::listen : rows_.front().row;
  auto group = [](Row row) {
    switch (row) {
      case Row::listen:
      case Row::paste:
        return 0;
      case Row::unfold:
      case Row::tray:
      case Row::surface:
        return 1;
      case Row::model:
        return 2;
      case Row::quit:
        return 3;
    }
    return 0;
  };
  for (size_t index = 0; index < rows_.size(); ++index) {
    const MenuRow& item = rows_[index];
    if (index > 0 && group(item.row) != group(previous)) {
      [self drawRule:NSMinY(item.rect) - kRuleH];
    }
    previous = item.row;
    const NSRect rect = item.rect;
    if (static_cast<NSInteger>(index) == selected_ && !item.off) {
      FalaFill(FalaRound(FalaSnap(rect), 8), fala_ui::White(0.10));
    }
    NSColor* ink = item.off ? fala_ui::White(0.38) : fala_ui::CardInk();
    const CGFloat right = NSMaxX(rect) - 10;
    if (item.row == Row::paste && NSHeight(rect) > kRowH) {
      const CGFloat top = NSMinY(rect) + (NSHeight(rect) - 29) / 2;
      FalaText([self titleOf:item.row], NSMinX(rect) + 10, top, 13, itemFont, ink, 0);
      NSString* text = [[NSString alloc] initWithBytes:picture_.front.front().text.value().data()
                                                length:picture_.front.front().text.value().size()
                                              encoding:NSUTF8StringEncoding];
      FalaText(FalaFit(text ?: @"", subFont, 200, 0), NSMinX(rect) + 10, top + 15, 14, subFont, fala_ui::CardInk4(), 0);
    } else {
      FalaText([self titleOf:item.row], NSMinX(rect) + 10, NSMinY(rect) + 10.5, 13, itemFont, ink, 0);
    }
    if (item.row == Row::listen || item.row == Row::quit) {
      NSString* key = item.row == Row::quit ? @"⌘Q"
                      : std::holds_alternative<fala::CardListening>(picture_.card) ? @"⌥ encerra"
                                                                                  : keyName(picture_);
      FalaCardKey(key, right - FalaCardKeyWidth(key, 6), NSMinY(rect) + 7, 6, fala_ui::CardKey(), fala_ui::CardInk());
    }
    if (item.row == Row::model) {
      FalaIconChevron(NSMakeRect(right - 10, NSMinY(rect) + 12, 10, 10), fala_ui::CardInk4(), 1.4);
      NSString* name = @"Whisper Turbo Q8";
      FalaText(name, right - 16 - FalaWidth(name, monoFont, 0), NSMinY(rect) + 11.25, 11.5, monoFont, fala_ui::CardInk4(), 0);
    }
  }
  // Rodapé: quantos recortes, o prazo e sem conta.
  const CGFloat foot = [self rowsBottom] + kRuleH;
  [self drawRule:[self rowsBottom]];
  NSString* count = [NSString stringWithFormat:@"%zu de %d · %d h", picture_.tray_count, fala::kTetoClips, fala::kPrazoHours];
  FalaText(count, kPad + 10, foot + 6, 16, monoFont, fala_ui::CardInk4(), 0);
  NSString* account = @"sem conta";
  FalaText(account, width - kPad - 10 - FalaWidth(account, monoFont, 0), foot + 6, 16, monoFont, fala_ui::CardInk4(), 0);
}

- (void)activate:(size_t)index {
  if (index >= rows_.size() || rows_[index].off) {
    return;
  }
  switch (rows_[index].row) {
    case Row::listen:
      if (self.onListen != nil) {
        self.onListen();
      }
      break;
    case Row::paste:
      if (self.onPaste != nil) {
        self.onPaste();
      }
      break;
    case Row::unfold:
      if (self.onUnfold != nil) {
        self.onUnfold();
      }
      break;
    case Row::tray:
      if (self.onTray != nil) {
        self.onTray();
      }
      break;
    case Row::surface:
      if (self.onSurface != nil) {
        self.onSurface();
      }
      break;
    case Row::model:
      if (self.onModel != nil) {
        self.onModel(rows_[index].rect);
      }
      break;
    case Row::quit:
      if (self.onQuit != nil) {
        self.onQuit();
      }
      break;
  }
}

- (void)mouseUp:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  for (size_t index = 0; index < rows_.size(); ++index) {
    if (NSPointInRect(point, rows_[index].rect)) {
      selected_ = static_cast<NSInteger>(index);
      [self setNeedsDisplay:YES];
      [self activate:index];
      return;
    }
  }
}

- (void)keyDown:(NSEvent*)event {
  const unsigned short code = event.keyCode;
  if (code == kVK_Return || code == kVK_ANSI_KeypadEnter) {
    if (selected_ >= 0) {
      [self activate:static_cast<size_t>(selected_)];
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
  std::vector<NSInteger> live;
  for (size_t index = 0; index < rows_.size(); ++index) {
    if (!rows_[index].off) {
      live.push_back(static_cast<NSInteger>(index));
    }
  }
  if (live.empty()) {
    return;
  }
  const NSInteger count = static_cast<NSInteger>(live.size());
  NSInteger slot = 0;
  if (home) {
    slot = 0;
  } else if (end) {
    slot = count - 1;
  } else {
    NSInteger current = 0;
    for (NSInteger index = 0; index < count; ++index) {
      if (live[static_cast<size_t>(index)] == selected_) {
        current = index;
      }
    }
    slot = down ? (current + 1) % count : (current - 1 + count) % count;
  }
  selected_ = live[static_cast<size_t>(slot)];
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
