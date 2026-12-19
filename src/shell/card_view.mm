#import "shell/card_view.h"

#import "shell/draw.h"
#import "shell/tokens.h"
#import "surfaces/gate.hpp"
#import "surfaces/notch.hpp"

#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

#include <cstdio>

extern "C" void fala_log_line(const char* line);

#include "fala/limits.hpp"

#include <algorithm>
#include <cmath>
#include <string>
#include <vector>

namespace ui = fala_ui;

namespace {

NSString* utf(const char* text) {
  if (text == nullptr || text[0] == '\0') {
    return @"";
  }
  return [NSString stringWithUTF8String:text] ?: @"";
}

NSString* utf(const std::string& text) { return utf(text.c_str()); }

void wipe(NSRect bounds) {
  [NSColor.clearColor set];
  NSRectFillUsingOperation(bounds, NSCompositingOperationCopy);
}

void prepare() {
  if (NSGraphicsContext.currentContext.CGContext != nil) {
    FalaPrepare(NSGraphicsContext.currentContext.CGContext);
  }
}

BOOL reduceMotion() { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }

const fala::Notice* noticeOf(const fala::Picture& picture) {
  if (const auto* idle = std::get_if<fala::CardIdle>(&picture.card)) {
    return &idle->notice;
  }
  return nullptr;
}

bool isIdle(const fala::Picture& picture) {
  const fala::Notice* notice = noticeOf(picture);
  return notice != nullptr && std::holds_alternative<fala::NoticeNone>(*notice) && picture.front.empty();
}

std::uint64_t firstKey(const std::set<fala::Key>& keys) {
  if (keys.empty() || keys.count(fala::Key{kVK_RightOption}) != 0) {
    return kVK_RightOption;
  }
  return keys.begin()->value;
}

CGFloat pulseAmount(CFTimeInterval time) {
  const double turn = std::fmod(time, ui::kPulse) / ui::kPulse;
  return 0.5 - 0.5 * std::cos(turn * 2 * M_PI);
}

// Duas linhas equilibradas, cortadas no espaço que deixa a linha mais longa mais curta.
NSArray<NSString*>* twoLines(NSString* text, NSFont* font) {
  NSArray<NSString*>* words = [text componentsSeparatedByString:@" "];
  if (words.count < 2) {
    return @[ text ];
  }
  CGFloat best = CGFLOAT_MAX;
  NSArray<NSString*>* chosen = @[ text ];
  for (NSUInteger cut = 1; cut < words.count; ++cut) {
    NSString* first = [[words subarrayWithRange:NSMakeRange(0, cut)] componentsJoinedByString:@" "];
    NSString* second = [[words subarrayWithRange:NSMakeRange(cut, words.count - cut)] componentsJoinedByString:@" "];
    const CGFloat widest = std::max(FalaWidth(first, font, 0), FalaWidth(second, font, 0));
    if (widest < best) {
      best = widest;
      chosen = @[ first, second ];
    }
  }
  return chosen;
}

struct ColaHit {
  NSRect rect{};
  std::uint64_t ident = 0;
  bool copy = false;
};

struct LineHit {
  NSRect rect{};
  fala::Blocker blocker = fala::Blocker::model;
};

enum class Mark { dot, seal, tray, cross, lock };

struct Header {
  Mark mark = Mark::dot;
  NSString* name = @"";
  NSString* meta = @"";
  BOOL metaSinal = NO;
  NSString* hintKey = nil;
  NSString* hintText = nil;
  CGFloat pulse = 0;
  // No cartão e no HUD a seta de subir fica no fim do cabeçalho, e a meta anda 30 pt para a esquerda.
  BOOL fold = NO;
};

CGFloat headerHeight(const Header& header) { return header.hintKey != nil ? 20 : 18; }

// Cabeça do cartão e do HUD: marca, nome à esquerda, meta ou dica à direita.
void drawHeader(const Header& header, CGFloat left, CGFloat right, CGFloat top) {
  const CGFloat height = headerHeight(header);
  CGFloat markW = 18;
  const NSRect box = NSMakeRect(left, top + (height - 18) / 2, 18, 18);
  switch (header.mark) {
    case Mark::dot: {
      markW = 8;
      NSRect dot = NSMakeRect(left, top + (height - 8) / 2, 8, 8);
      const CGFloat scale = 1 - 0.3 * header.pulse;
      if (scale < 1) {
        dot = NSInsetRect(dot, 4 * (1 - scale), 4 * (1 - scale));
      }
      [ui::Sinal() setFill];
      [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
      break;
    }
    case Mark::seal:
      [ui::Sinal() setFill];
      [[NSBezierPath bezierPathWithOvalInRect:box] fill];
      FalaIconCheck(NSMakeRect(NSMinX(box) + 4, NSMinY(box) + 4, 10, 10), ui::ButtonInk(), 1.8);
      break;
    case Mark::tray:
      FalaIconTray(box, ui::White(0.75), 1.5);
      break;
    case Mark::cross:
      FalaIconCross(box, ui::CardInk3(), 1.5);
      break;
    case Mark::lock:
      FalaIconLock(box, ui::White(0.75), 1.5);
      break;
  }
  FalaText(header.name, left + markW + 8, top + (height - 18) / 2, 18, FalaSans(14, 600), ui::CardInk(), 0);
  if (header.fold) {
    FalaIconFold(NSMakeRect(right - 17, top + (height - 12) / 2, 12, 12), ui::CardInk3(), 1.5, YES);
    right -= 30;
  }
  if (header.hintKey != nil) {
    NSFont* hint = FalaSans(12, 400);
    const CGFloat keyW = FalaCardKeyWidth(header.hintKey, 5);
    const CGFloat textW = FalaWidth(header.hintText, hint, 0);
    const CGFloat x = right - (keyW + 6 + textW);
    FalaCardKey(header.hintKey, x, top + (height - 20) / 2, 5, ui::CardKey(), ui::CardInk());
    FalaText(header.hintText, x + keyW + 6, top + (height - 16) / 2, 16, hint, ui::CardInk3(), 0);
  } else if (header.meta.length > 0) {
    NSFont* meta = FalaMono(11.5, 500);
    const CGFloat width = FalaWidth(header.meta, meta, 0);
    FalaText(header.meta, right - width, top + (height - 16) / 2, 16, meta,
             header.metaSinal ? ui::Sinal() : ui::CardInk3(), 0);
  }
}

// A onda: uma barra por nível, do mais antigo à esquerda ao mais novo à direita.
void drawWave(CGFloat left, CGFloat top, CGFloat width, CGFloat height, int bars, CGFloat reach,
              NSArray<NSNumber*>* levels) {
  const CGFloat gap = (width - bars * 4.0) / (bars - 1);
  const NSInteger count = static_cast<NSInteger>(levels.count);
  for (int index = 0; index < bars; ++index) {
    double level = 0;
    const NSInteger source = count - bars + index;
    if (source >= 0) {
      level = std::clamp(levels[static_cast<NSUInteger>(source)].doubleValue, 0.0, 1.0);
    }
    const CGFloat bar = 4 + level * reach;
    // A referência é um flex com space-between: o Chrome põe cada barra no ponto inteiro, com o meio subindo.
    const NSRect rect = FalaSnap(NSMakeRect(left + index * (4 + gap), top + (height - bar) / 2, 4, bar));
    FalaFill(FalaRound(rect, 2), ui::Sinal());
  }
}

void drawSkeleton(CGFloat left, CGFloat top, CGFloat width, CGFloat fade) {
  NSColor* ink = ui::White(0.18 * fade);
  FalaFill(FalaRound(NSMakeRect(left, top + 4, width, 8), 4), ink);
  FalaFill(FalaRound(NSMakeRect(left, top + 19, width * 0.62, 8), 4), ink);
}

CGFloat skeletonFade(BOOL animates) {
  if (!animates || reduceMotion()) {
    return 1;
  }
  const double turn = std::fmod(CACurrentMediaTime(), ui::kSkeleton) / ui::kSkeleton;
  return 1 - 0.55 * (0.5 - 0.5 * std::cos(turn * 2 * M_PI));
}

void drawRule(CGFloat left, CGFloat top, CGFloat width, NSColor* color) {
  FalaFillRect(NSMakeRect(left, top, width, 1), color);
}

void drawFoot(NSString* left, NSString* right, CGFloat x, CGFloat end, CGFloat top) {
  drawRule(x, top, end - x, ui::CardRule());
  FalaText(left, x, top + 11, 16, FalaSans(11.5, 400), ui::CardInk4(), 0);
  NSFont* mono = FalaMono(11.5, 400);
  FalaText(right, end - FalaWidth(right, mono, 0), top + 11, 16, mono, ui::CardInk4(), 0);
}

// Guardada: o texto não entrou em campo nenhum, então o botão copia em vez de colar.
// Depois da cópia ele fica Copiado, no sinal suave, como o Colado dos recortes.
NSRect drawCopyButton(CGFloat right, CGFloat top, CGFloat padding, BOOL copied) {
  NSFont* font = FalaSans(13, 600);
  NSString* title = copied ? @"Copiado" : @"copia";
  const CGFloat textW = FalaWidth(title, font, 0);
  const NSRect rect = NSMakeRect(right - (textW + 2 * padding), top, textW + 2 * padding, 32);
  FalaFill(FalaRound(FalaSnap(rect), 9), copied ? ui::SinalSoft() : ui::CardInk());
  FalaText(title, NSMinX(rect) + padding, top + 9.5, 13, font, copied ? ui::Sinal() : ui::ButtonInk(), 0);
  return rect;
}

CGFloat outlineButtonWidth(NSString* title, CGFloat padding) {
  return FalaWidth(title, FalaSans(13, 600), 0) + 2 * padding + 2;
}

NSRect drawOutlineButton(NSString* title, CGFloat x, CGFloat top, CGFloat padding) {
  NSFont* font = FalaSans(13, 600);
  const NSRect rect = NSMakeRect(x, top, outlineButtonWidth(title, padding), 32);
  FalaStroke(FalaRound(NSInsetRect(FalaSnap(rect), 0.5, 0.5), 8.5), ui::CardBorderStrong(), 1);
  FalaText(title, x + padding + 1, top + 9.5, 13, font, ui::CardInk(), 0);
  return rect;
}

enum class GateKind { none, fetching, failed, permissions, model, ready };

GateKind gateKind(const fala::Picture& picture) {
  if (std::holds_alternative<fala::GateFetching>(picture.gate)) {
    return GateKind::fetching;
  }
  if (std::holds_alternative<fala::GateFetchFailed>(picture.gate)) {
    return GateKind::failed;
  }
  if (std::holds_alternative<fala::GateReady>(picture.gate)) {
    return GateKind::ready;
  }
  const auto* blocked = std::get_if<fala::GateBlocked>(&picture.gate);
  if (blocked == nullptr) {
    return GateKind::none;
  }
  const bool permission = blocked->missing.count(fala::Blocker::microphone) != 0 ||
                          blocked->missing.count(fala::Blocker::accessibility) != 0;
  if (permission) {
    return GateKind::permissions;
  }
  if (blocked->missing.count(fala::Blocker::model) != 0) {
    return GateKind::model;
  }
  return GateKind::none;
}

NSString* gigabytes(double bytes) {
  NSString* text = [NSString stringWithFormat:@"%.1f", bytes / 1e9];
  return [text stringByReplacingOccurrencesOfString:@"." withString:@","];
}

}  // namespace

@implementation FalaCardView {
  fala::Picture picture_;
  BOOL ready_;
  NSTimer* timer_;
  std::vector<ColaHit> cola_;
}

- (instancetype)initWithFrame:(NSRect)frame {
  self = [super initWithFrame:frame];
  if (self != nil) {
    _animates = YES;
    _idleBodyWidth = ui::kIdleBodyW;
  }
  return self;
}

- (void)dealloc {
  [timer_ invalidate];
}

- (BOOL)isFlipped {
  return YES;
}

- (BOOL)isOpaque {
  return NO;
}

- (void)setPicture:(const fala::Picture&)picture {
  picture_ = picture;
  ready_ = YES;
  [self syncTimer];
  [self setNeedsDisplay:YES];
}

- (void)setAnimates:(BOOL)animates {
  _animates = animates;
  [self syncTimer];
  [self setNeedsDisplay:YES];
}

- (void)setLevels:(NSArray<NSNumber*>*)levels {
  _levels = [levels copy];
  [self setNeedsDisplay:YES];
}

- (void)setFolded:(BOOL)folded {
  _folded = folded;
  [self setNeedsDisplay:YES];
}

- (BOOL)idle {
  return !ready_ || isIdle(picture_) || self.folded;
}

// No ocioso recolhido há um cartão à espera, e a seta de descer aparece.
- (BOOL)waiting {
  return self.folded && ready_ && !isIdle(picture_);
}

- (CGFloat)idleWidth {
  return std::max<CGFloat>(self.idleBodyWidth, 40) + 2 * ui::kIdleShoulder;
}

- (NSSize)fittedSize {
  if ([self idle]) {
    return NSMakeSize([self idleWidth], ui::kIdleH + self.contentShift);
  }
  return NSMakeSize(ui::kCardW, [self paintCard:NO] + ui::kCardPadBottom);
}

- (NSRect)bodyRect {
  if ([self idle]) {
    return NSMakeRect(ui::kIdleShoulder, 0, NSWidth(self.bounds) - 2 * ui::kIdleShoulder, NSHeight(self.bounds));
  }
  return NSMakeRect(ui::kShoulder, 0, ui::kCardBodyW, NSHeight(self.bounds));
}

- (BOOL)live {
  return std::holds_alternative<fala::CardListening>(picture_.card) ||
         std::holds_alternative<fala::CardWriting>(picture_.card);
}

- (void)syncTimer {
  const BOOL live = self.animates && ready_ && [self live];
  if (live && timer_ == nil) {
    __weak FalaCardView* weak = self;
    timer_ = [NSTimer scheduledTimerWithTimeInterval:1.0 / 30.0
                                             repeats:YES
                                               block:^(NSTimer*) {
                                                 [weak setNeedsDisplay:YES];
                                               }];
  } else if (!live && timer_ != nil) {
    [timer_ invalidate];
    timer_ = nil;
  }
}

- (CGFloat)pulse {
  if (!self.animates || reduceMotion()) {
    return 0;
  }
  return pulseAmount(CACurrentMediaTime());
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  prepare();
  wipe(self.bounds);
  cola_.clear();
  const CGFloat height = NSHeight(self.bounds);
  if ([self idle]) {
    const CGFloat body = NSWidth(self.bounds) - 2 * ui::kIdleShoulder;
    FalaFill(FalaShoulders(ui::kIdleShoulder, body, ui::kIdleShoulder), ui::Notch());
    FalaFill(FalaBottomRound(NSMakeRect(ui::kIdleShoulder, 0, body, height), ui::kIdleRadius), ui::Notch());
    if (self.showsLens) {
      const NSRect lens = NSMakeRect(ui::kIdleShoulder + (body - ui::kLensSize) / 2, ui::kLensTop, ui::kLensSize,
                                     ui::kLensSize);
      [ui::Lens() setFill];
      [[NSBezierPath bezierPathWithOvalInRect:lens] fill];
    }
    // O ponto vai na faixa esquerda, ao lado da câmera: sob o notch a tela não acende.
    NSRect dot = NSMakeRect(ui::kIdleShoulder + 5, (height - 8) / 2, 8, 8);
    if ([self waiting] && [self live]) {
      const CGFloat scale = 1 - 0.3 * [self pulse];
      dot = NSInsetRect(dot, 4 * (1 - scale), 4 * (1 - scale));
    }
    [ui::Sinal() setFill];
    [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
    if ([self waiting]) {
      FalaIconFold(NSMakeRect(ui::kIdleShoulder + body - 15, (height - 12) / 2, 12, 12), ui::CardInk3(), 1.5, NO);
    }
    return;
  }
  FalaFill(FalaShoulders(ui::kShoulder, ui::kCardBodyW, ui::kShoulder), ui::Notch());
  FalaFill(FalaBottomRound(NSMakeRect(ui::kShoulder, 0, ui::kCardBodyW, height), ui::kCardRadius), ui::Notch());
  if (self.showsLens) {
    const NSRect lens = NSMakeRect(ui::kShoulder + (ui::kCardBodyW - ui::kLensSize) / 2,
                                   ui::kLensTop + self.contentShift / 2, ui::kLensSize, ui::kLensSize);
    [ui::Lens() setFill];
    [[NSBezierPath bezierPathWithOvalInRect:lens] fill];
  }
  [self paintCard:YES];
}

// Desenha o conteúdo, ou só mede quando draw é NO. Devolve o fim do conteúdo, antes do respiro de baixo.
- (CGFloat)paintCard:(BOOL)draw {
  const auto paint = fala::paint_card(picture_);
  const CGFloat left = ui::kShoulder + ui::kCardPadX;
  const CGFloat right = ui::kShoulder + ui::kCardBodyW - ui::kCardPadX;
  const CGFloat width = right - left;
  const CGFloat gap = ui::kCardGap;
  CGFloat y = ui::kCardPadTop + self.contentShift;
  NSFont* line = FalaSans(13, 400);

  if (const auto* listening = std::get_if<fala::CardListening>(&picture_.card)) {
    const BOOL remain = std::holds_alternative<fala::RemainingLeft>(listening->remaining);
    Header header;
    header.fold = YES;
    header.name = utf(paint.line);
    header.meta = utf(paint.meta);
    header.metaSinal = remain;
    header.pulse = draw ? [self pulse] : 0;
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 18 + gap;
    if (draw) {
      drawWave(left, y, width, 36, ui::kCardBars, 30, self.levels);
    }
    y += 36 + gap;
    if (draw) {
      FalaFill(FalaRound(NSMakeRect(left, y, width, 2), 1), ui::CardTrack());
      const CGFloat heard = width * std::clamp(listening->heard, 0.0, 1.0);
      if (heard > 0.5) {
        FalaFill(FalaRound(FalaSnap(NSMakeRect(left, y, heard, 2)), 1), remain ? ui::Sinal() : ui::CardHeard());
      }
    }
    y += 2 + gap;
    if (draw) {
      FalaText(utf(paint.phrase), left, y + 1, 18, line, ui::CardInk2(), 0);
      NSString* key = FalaKeyGlyph(firstKey(picture_.listen));
      NSFont* hint = FalaSans(12, 400);
      const CGFloat keyW = FalaCardKeyWidth(key, 5);
      const CGFloat x = right - (keyW + 6 + FalaWidth(@"encerra", hint, 0));
      FalaCardKey(key, x, y, 5, ui::CardKey(), ui::CardInk());
      FalaText(@"encerra", x + keyW + 6, y + 2, 16, hint, ui::CardInk3(), 0);
    }
    return y + 20;
  }

  if (std::holds_alternative<fala::CardWriting>(picture_.card)) {
    Header header;
    header.fold = YES;
    header.name = utf(paint.line);
    header.hintKey = @"esc";
    header.hintText = @"cancela";
    header.pulse = draw ? [self pulse] : 0;
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 20 + gap;
    if (draw) {
      drawSkeleton(left, y, width, skeletonFade(self.animates));
    }
    y += 31 + gap;
    if (draw) {
      FalaText(utf(paint.phrase), left, y, 18, line, ui::CardInk2(), 0);
    }
    return y + 18;
  }

  const fala::Notice* notice = noticeOf(picture_);
  if (notice == nullptr) {
    return y;
  }

  if (std::holds_alternative<fala::NoticeNone>(*notice)) {
    const std::size_t shown = std::min<std::size_t>(picture_.front.size(), fala::kCardClips);
    Header header;
    header.fold = YES;
    header.name = @"Recortes";
    header.meta = [NSString stringWithFormat:@"os %zu mais novos", shown];
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 18 + gap;
    NSFont* button = FalaSans(12, 600);
    for (std::size_t index = 0; index < shown; ++index) {
      const CGFloat top = y + static_cast<CGFloat>(index) * 44;
      if (!draw) {
        continue;
      }
      const auto& clip = picture_.front[index];
      const BOOL pasted = self.pastedIdent != 0 && clip.id == self.pastedIdent;
      NSString* label = pasted ? @"Colado" : @"cola";
      const CGFloat labelW = FalaWidth(label, button, 0);
      const CGFloat buttonW = pasted ? labelW + 20 : labelW + 26;
      const NSRect rect = NSMakeRect(right - 5 - buttonW, top + 5, buttonW, 28);
      FalaFill(FalaRound(NSMakeRect(left, top, width, 38), 11), ui::CardRow());
      NSString* text = FalaFit(utf(clip.text.value()), line, NSMinX(rect) - 10 - (left + 12), 0);
      FalaText(text, left + 12, top + 10, 18, line, ui::CardInk(), 0);
      if (pasted) {
        FalaFill(FalaRound(FalaSnap(rect), 8), ui::SinalSoft());
        FalaText(label, NSMinX(rect) + 10, top + 13, 12, button, ui::Sinal(), 0);
      } else {
        FalaStroke(FalaRound(NSInsetRect(FalaSnap(rect), 0.5, 0.5), 7.5), ui::CardBorder(), 1);
        FalaText(label, NSMinX(rect) + 13, top + 13, 12, button, ui::CardInk(), 0);
        cola_.push_back(ColaHit{rect, clip.id});
      }
    }
    if (shown > 0) {
      y += static_cast<CGFloat>(shown) * 38 + static_cast<CGFloat>(shown - 1) * 6 + gap;
    }
    if (draw) {
      const std::size_t total = picture_.tray_count != 0 ? picture_.tray_count : picture_.front.size();
      NSString* count = [NSString stringWithFormat:@"%zu de %d · %d h", total, fala::kTetoClips, fala::kPrazoHours];
      FalaText(count, left, y + 2, 16, FalaMono(11.5, 500), ui::CardInk4(), 0);
      NSString* key = FalaKeyShort(firstKey(picture_.listen));
      FalaCardKey(key, right - FalaCardKeyWidth(key, 6), y, 6, ui::CardKey(), ui::CardInk());
    }
    return y + 20;
  }

  if (std::holds_alternative<fala::NoticeDelivered>(*notice)) {
    Header header;
    header.fold = YES;
    header.mark = Mark::seal;
    header.name = utf(paint.line);
    header.meta = utf(paint.meta);
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 18 + gap;
    if (draw) {
      NSFont* phrase = FalaSans(16, 500);
      FalaText(FalaFit(utf(paint.phrase), phrase, width, 0), left, y, 22, phrase, ui::CardInk(), 0);
    }
    y += 22 + gap;
    if (draw) {
      drawFoot(utf(paint.foot_left), utf(paint.foot_right), left, right, y);
    }
    return y + 27;
  }

  if (std::holds_alternative<fala::NoticeHeld>(*notice) ||
      std::holds_alternative<fala::NoticeColaDidNotEnter>(*notice)) {
    Header header;
    header.fold = YES;
    header.mark = Mark::tray;
    header.name = utf(paint.line);
    header.meta = utf(paint.meta);
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 18 + gap;
    if (draw) {
      std::uint64_t clip = 0;
      if (const auto* held = std::get_if<fala::NoticeHeld>(notice)) {
        clip = held->clip;
      } else {
        clip = std::get<fala::NoticeColaDidNotEnter>(*notice).clip;
      }
      const NSRect button = drawCopyButton(right, y + 5.5, 16, clip != 0 && self.copiedIdent == clip);
      NSFont* phrase = FalaSans(15, 500);
      const CGFloat room = NSMinX(button) - 14 - left;
      FalaText(FalaFit(utf(paint.phrase), phrase, room, 0), left, y, 21, phrase, ui::CardInk(), 0);
      FalaText(FalaFit(utf(paint.sub), FalaSans(12.5, 400), room, 0), left, y + 25, 18, FalaSans(12.5, 400),
               ui::CardInk3(), 0);
      cola_.push_back(ColaHit{button, clip, true});
    }
    return y + 43;
  }

  if (std::holds_alternative<fala::NoticePassword>(*notice)) {
    Header header;
    header.fold = YES;
    header.mark = Mark::lock;
    header.name = utf(paint.line);
    header.meta = utf(paint.meta);
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 18 + gap;
    NSFont* phrase = FalaSans(15, 500);
    NSArray<NSString*>* lines = twoLines(utf(paint.phrase), phrase);
    for (NSUInteger index = 0; index < lines.count; ++index) {
      if (draw) {
        FalaText(lines[index], left, y + 21 * index, 21, phrase, ui::CardInk(), 0);
      }
    }
    y += 21 * lines.count + 4;
    if (draw) {
      FalaText(utf(paint.sub), left, y, 18, FalaSans(12.5, 400), ui::CardInk3(), 0);
    }
    return y + 18;
  }

  if (const auto* discarded = std::get_if<fala::NoticeDiscarded>(notice)) {
    Header header;
    header.fold = YES;
    header.mark = Mark::cross;
    header.name = utf(paint.line);
    header.meta = utf(paint.meta);
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 18 + gap;
    NSFont* phrase = FalaSans(15, 500);
    NSFont* sub = FalaSans(12.5, 400);
    if (discarded->why == fala::DiscardWhy::model_failed) {
      NSString* control = utf(paint.control);
      if (draw) {
        const CGFloat buttonW = outlineButtonWidth(control, 14);
        drawOutlineButton(control, right - buttonW, y, 14);
        FalaText(utf(paint.phrase), left, y + 5.5, 21, phrase, ui::CardFaded(), 0);
      }
      y += 32 + gap;
      if (draw) {
        FalaText(utf(paint.sub), left, y, 18, sub, ui::CardInk3(), 0);
      }
      return y + 18;
    }
    if (draw) {
      FalaText(utf(paint.phrase), left, y, 21, phrase, ui::CardFaded(), 0);
    }
    y += 21;
    if (!paint.sub.empty()) {
      if (draw) {
        FalaText(utf(paint.sub), left, y + 4, 18, sub, ui::CardInk3(), 0);
      }
      y += 22;
    }
    y += gap;
    if (draw) {
      drawFoot(utf(paint.foot_left), utf(paint.foot_right), left, right, y);
    }
    return y + 27;
  }
  return y;
}

// O painel não ativa o app. A vista aceita o primeiro clique e fica com o mouseDown, para o mouseUp chegar aqui.
- (BOOL)acceptsFirstMouse:(NSEvent*)event {
  (void)event;
  return YES;
}

// O log diz onde o clique caiu, em pontos do cartão, para conferir se a faixa do notch recebe o clique.
- (void)mouseDown:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  char line[96];
  snprintf(line, sizeof line, "Fala! notch: clique em %.0f,%.0f de %.0fx%.0f", point.x, point.y,
           NSWidth(self.bounds), NSHeight(self.bounds));
  fala_log_line(line);
}

- (void)mouseUp:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  if ([self waiting]) {
    const CGFloat body = NSWidth(self.bounds) - 2 * ui::kIdleShoulder;
    const NSRect descer = NSMakeRect(ui::kIdleShoulder + body - 18, 0, 18 + ui::kIdleShoulder, NSHeight(self.bounds));
    if (NSPointInRect(point, descer) && self.onUnfold != nil) {
      self.onUnfold();
      return;
    }
  } else if (![self idle]) {
    // A seta fecha o cabeçalho, como no HUD. Na faixa do notch, a barra de menus ficava com o clique: no Mac do
    // dono nenhum clique ali chegou à janela do cartão. O alvo começa 8 pt abaixo da faixa.
    const CGFloat top = ui::kCardPadTop + self.contentShift;
    const CGFloat right = ui::kShoulder + ui::kCardBodyW - ui::kCardPadX;
    const NSRect subir = NSMakeRect(right - 28, top - 8, 28 + ui::kCardPadX, 36);
    if (NSPointInRect(point, subir) && self.onFold != nil) {
      self.onFold();
      return;
    }
  }
  for (const auto& hit : cola_) {
    if (!NSPointInRect(point, hit.rect)) {
      continue;
    }
    if (hit.copy && self.onCopy != nil) {
      self.onCopy(hit.ident);
      return;
    }
    if (!hit.copy && self.onCola != nil) {
      self.onCola(hit.ident);
      return;
    }
  }
  fala_log_line("Fala! notch: toque no cartão");
  if (self.onTap != nil) {
    self.onTap();
  }
}

@end

@implementation FalaGateView {
  fala::Picture picture_;
  BOOL ready_;
  NSRect pull_;
  BOOL pullOn_;
  NSRect close_;
  std::vector<LineHit> lines_;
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

- (void)setPicture:(const fala::Picture&)picture {
  picture_ = picture;
  ready_ = YES;
  [self setNeedsDisplay:YES];
}

- (BOOL)showsGate {
  return ready_ && gateKind(picture_) != GateKind::none;
}

- (NSSize)fittedSize {
  if (![self showsGate]) {
    return NSZeroSize;
  }
  return NSMakeSize(ui::kStepW, ui::kStepH);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  prepare();
  wipe(self.bounds);
  pullOn_ = NO;
  lines_.clear();
  if (![self showsGate]) {
    return;
  }
  const ui::Paper paper = ui::PaperFor(ui::IsDark(self));
  NSBezierPath* shape = FalaRound(self.bounds, ui::kWindowRadius);
  FalaFill(shape, paper.window);
  FalaTrafficLights(16, 16);
  close_ = NSMakeRect(12, 12, 20, 20);
  const GateKind kind = gateKind(picture_);
  if (kind == GateKind::permissions) {
    [self drawPermissions:paper];
  } else {
    [self drawStep:kind paper:paper];
  }
  FalaStroke(FalaRound(NSInsetRect(self.bounds, 0.5, 0.5), ui::kWindowRadius - 0.5), paper.outline, 1);
}

- (void)drawMarkAt:(NSPoint)origin {
  const NSRect box = NSMakeRect(origin.x, origin.y, 52, 52);
  FalaFill(FalaRound(box, 12), ui::ButtonInk());
  const CGFloat heights[5] = {12, 24, 16, 17, 4};
  FalaMark(box, 4, 3, 2, 3, heights, ui::Sinal(), ui::CardInk());
}

- (void)drawEyebrow:(NSString*)text top:(CGFloat)top paper:(const ui::Paper&)paper {
  NSFont* font = FalaMono(11, 500);
  FalaText(text, 28, top, 16, font, paper.ink3, 11 * 0.08);
}

- (void)drawTitle:(NSArray<NSString*>*)lines top:(CGFloat)top paper:(const ui::Paper&)paper {
  NSFont* font = FalaSans(24, 700);
  for (NSUInteger index = 0; index < lines.count; ++index) {
    FalaText(lines[index], 28, top + 30 * index, 30, font, paper.ink, -0.48);
  }
}

- (void)drawSupport:(NSArray<NSString*>*)lines top:(CGFloat)top paper:(const ui::Paper&)paper {
  NSFont* font = FalaSans(14, 400);
  for (NSUInteger index = 0; index < lines.count; ++index) {
    FalaText(lines[index], 28, top + 20 * index, 20, font, paper.ink2, 0);
  }
}

- (void)drawFine:(CGFloat)rule paper:(const ui::Paper&)paper {
  FalaFillRect(NSMakeRect(28, rule, 344, 1), paper.rule);
  FalaIconLock(NSMakeRect(28, rule + 19, 14, 14), paper.ink2, 1.6);
  FalaText(@"Sem conta, sem áudio à mostra. Só o texto entra.", 50, rule + 17, 18, FalaSans(12.5, 400), paper.ink2,
           0);
}

- (void)drawPrimary:(NSString*)title paper:(const ui::Paper&)paper {
  pull_ = NSMakeRect(28, 408, 344, 44);
  pullOn_ = YES;
  FalaFill(FalaRound(pull_, 11), paper.primary);
  NSFont* font = FalaSans(14, 600);
  FalaText(title, 28 + (344 - FalaWidth(title, font, 0)) / 2, 423, 14, font, paper.primaryInk, 0);
}

- (void)drawBox:(NSString*)text ring:(BOOL)ring paper:(const ui::Paper&)paper {
  FalaFill(FalaRound(NSMakeRect(28, 254, 344, 48), 12), paper.box);
  CGFloat x = 44;
  if (ring) {
    [ui::Sinal() setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(41, 271, 14, 14)] fill];
    [paper.ink setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(44, 274, 8, 8)] fill];
    x = 62;
  }
  FalaText(text, x, 268, 20, FalaSans(13.5, 400), paper.boxInk, 0);
}

- (void)drawStep:(GateKind)kind paper:(const ui::Paper&)paper {
  const double total = static_cast<double>(self.totalBytes);
  if (kind == GateKind::model || kind == GateKind::fetching) {
    [self drawMarkAt:NSMakePoint(28, 52)];
    [self drawEyebrow:@"PRIMEIRA TOMADA" top:126 paper:paper];
    [self drawTitle:@[ @"Preparando o Fala!" ] top:150 paper:paper];
  }
  if (kind == GateKind::model) {
    [self drawSupport:@[ @"O Fala! precisa do modelo neste Mac." ] top:186 paper:paper];
    if (total > 0) {
      NSString* size = [NSString stringWithFormat:@"2 arquivos · %@ GB", gigabytes(total)];
      FalaText(size, 28, 234, 16, FalaMono(11.5, 400), paper.ink3, 0);
    }
    [self drawFine:357 paper:paper];
    [self drawPrimary:@"Baixar" paper:paper];
    return;
  }
  if (kind == GateKind::fetching) {
    [self drawSupport:@[ @"Baixando o modelo para este Mac.", @"Uma vez só." ] top:186 paper:paper];
    const auto* fetching = std::get_if<fala::GateFetching>(&picture_.gate);
    const double fraction = fetching == nullptr ? 0 : std::clamp(fetching->fraction, 0.0, 1.0);
    NSFont* percentFont = FalaFont(40, 700, NO, YES);
    NSString* percent = [NSString stringWithFormat:@"%d%%", static_cast<int>(std::lround(fraction * 100.0))];
    FalaText(percent, 28, 254, 44, percentFont, paper.ink, -1.2);
    if (fetching != nullptr && fetching->minutes > 0) {
      NSFont* restFont = FalaMono(12.5, 500);
      NSString* rest = fetching->minutes == 1 ? @"1 min restante"
                                              : [NSString stringWithFormat:@"%d min restantes", fetching->minutes];
      const CGFloat top = FalaBaselineTop(percentFont, 254, 44, restFont, 16);
      FalaText(rest, 372 - FalaWidth(rest, restFont, 0), top, 16, restFont, paper.count, 0);
    }
    FalaFill(FalaRound(NSMakeRect(28, 308, 344, 6), 3), paper.track);
    if (344 * fraction > 0.5) {
      FalaFill(FalaRound(FalaSnap(NSMakeRect(28, 308, 344 * fraction, 6)), 3), paper.ink);
    }
    NSFont* small = FalaMono(11.5, 400);
    FalaText(@"2 arquivos", 28, 324, 16, small, paper.ink3, 0);
    if (total > 0) {
      NSString* done = [NSString stringWithFormat:@"%@ de %@ GB", gigabytes(total * fraction), gigabytes(total)];
      FalaText(done, 372 - FalaWidth(done, small, 0), 324, 16, small, paper.ink3, 0);
    }
    [self drawFine:417 paper:paper];
    return;
  }
  if (kind == GateKind::failed) {
    const NSRect circle = NSMakeRect(28, 52, 52, 52);
    FalaStroke([NSBezierPath bezierPathWithOvalInRect:NSInsetRect(circle, 0.75, 0.75)], paper.ink, 1.5);
    FalaIconBang(NSMakeRect(43, 67, 22, 22), paper.ink, 2);
    [self drawTitle:@[ @"O download falhou" ] top:150 paper:paper];
    [self drawSupport:@[ @"O modelo não chegou ao Mac.", @"Nada foi ativado." ] top:186 paper:paper];
    [self drawBox:@"Verifique a conexão e tente de novo." ring:NO paper:paper];
    [self drawPrimary:@"Tentar de novo" paper:paper];
    return;
  }
  if (kind == GateKind::ready) {
    const NSRect circle = NSMakeRect(28, 52, 52, 52);
    [ui::Sinal() setFill];
    [[NSBezierPath bezierPathWithOvalInRect:circle] fill];
    FalaIconCheck(NSMakeRect(42, 66, 24, 24), ui::ButtonInk(), 1.3);
    [self drawTitle:@[ @"Pronto para ouvir" ] top:150 paper:paper];
    [self drawSupport:@[ @"O modelo está neste Mac.", @"A primeira tomada é sua." ] top:186 paper:paper];
    [self drawBox:@"O modelo está pronto para ouvir." ring:YES paper:paper];
    [self drawPrimary:@"Começar" paper:paper];
  }
}

- (void)drawPermissions:(const ui::Paper&)paper {
  [self drawEyebrow:@"PRIMEIROS PASSOS" top:74 paper:paper];
  [self drawTitle:@[ @"Duas permissões,", @"uma tomada." ] top:98 paper:paper];
  [self drawSupport:@[ @"Para ouvir, colar no campo ativo", @"e ler a Option direita." ] top:164 paper:paper];
  FalaStroke(FalaRound(NSMakeRect(28.5, 226.5, 343, 130), 11.5), paper.rule, 1);
  FalaFillRect(NSMakeRect(29, 291, 342, 1), paper.rule);
  std::set<fala::Blocker> missing;
  if (const auto* blocked = std::get_if<fala::GateBlocked>(&picture_.gate)) {
    missing = blocked->missing;
  }
  const fala::Blocker rows[] = {fala::Blocker::microphone, fala::Blocker::accessibility};
  NSString* names[] = {@"Microfone", @"Acessibilidade"};
  NSString* helps[] = {@"para ouvir a tomada", @"para colar e ler a Option direita"};
  const CGFloat tops[] = {241, 306};
  int granted = 0;
  for (int index = 0; index < 2; ++index) {
    const BOOL on = missing.count(rows[index]) == 0;
    if (on) {
      granted += 1;
    }
    const CGFloat top = tops[index];
    const NSRect tile = NSMakeRect(43, top + 2, 32, 32);
    FalaFill(FalaRound(tile, 9), paper.tile);
    const NSRect icon = NSMakeRect(50, top + 9, 18, 18);
    if (rows[index] == fala::Blocker::microphone) {
      FalaIconMic(icon, paper.ink2, 1.5);
    } else {
      FalaIconPerson(icon, paper.ink2, 1.5);
    }
    FalaText(names[index], 87, top, 18, FalaSans(14, 600), paper.ink, 0);
    FalaText(helps[index], 87, top + 18, 18, FalaSans(12, 400), paper.ink2, 0);
    const NSRect toggle = NSMakeRect(317, top + 6, 40, 24);
    FalaFill(FalaRound(toggle, 12), on ? ui::Sinal() : paper.toggle);
    if (on) {
      [ui::ButtonInk() setFill];
      [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(335, top + 8, 20, 20)] fill];
    } else {
      [ui::Srgb(0, 0, 0, 0.12) setFill];
      [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(319, top + 9, 20, 20)] fill];
      [paper.knob setFill];
      [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(319, top + 8, 20, 20)] fill];
    }
    lines_.push_back(LineHit{NSMakeRect(29, top - 14, 342, 64), rows[index]});
  }
  for (int index = 0; index < 2; ++index) {
    [(index < granted ? paper.ink : paper.toggle) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(28 + index * 12, 428, 8, 8)] fill];
  }
  NSString* count = [NSString stringWithFormat:@"%d de 2 concedidas", granted];
  FalaText(count, 56, 424, 16, FalaMono(12.5, 500), paper.count, 0);
  const BOOL enabled = granted == 2;
  NSFont* font = FalaSans(14, 600);
  NSString* title = @"Continuar";
  const CGFloat width = FalaWidth(title, font, 0) + 36;
  pull_ = NSMakeRect(372 - width, 412, width, 40);
  pullOn_ = enabled;
  FalaFill(FalaRound(FalaSnap(pull_), 10), enabled ? paper.primary : paper.disabled);
  FalaText(title, NSMinX(pull_) + 18, 425, 14, font, enabled ? paper.primaryInk : paper.disabledInk, 0);
}

- (void)mouseDown:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  if (point.y <= 44 && !NSPointInRect(point, close_)) {
    [self.window performWindowDragWithEvent:event];
  }
}

- (void)mouseUp:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  if (NSPointInRect(point, close_) && self.onClose != nil) {
    self.onClose();
    return;
  }
  if (pullOn_ && NSPointInRect(point, pull_) && self.onPull != nil) {
    self.onPull();
    return;
  }
  for (const auto& hit : lines_) {
    if (NSPointInRect(point, hit.rect) && self.onLine != nil) {
      self.onLine(hit.blocker);
      return;
    }
  }
}

@end

@implementation FalaHudView {
  fala::Picture picture_;
  BOOL ready_;
  NSRect action_;
  uint64_t actionIdent_;
  BOOL retry_;
  NSTimer* timer_;
}

- (instancetype)initWithFrame:(NSRect)frame {
  self = [super initWithFrame:frame];
  if (self != nil) {
    _animates = YES;
  }
  return self;
}

- (void)dealloc {
  [timer_ invalidate];
}

- (BOOL)isFlipped {
  return YES;
}

- (BOOL)isOpaque {
  return NO;
}

- (void)setPicture:(const fala::Picture&)picture {
  picture_ = picture;
  ready_ = YES;
  [self syncTimer];
  [self setNeedsDisplay:YES];
}

- (void)setAnimates:(BOOL)animates {
  _animates = animates;
  [self syncTimer];
  [self setNeedsDisplay:YES];
}

- (void)setLevels:(NSArray<NSNumber*>*)levels {
  _levels = [levels copy];
  [self setNeedsDisplay:YES];
}

- (void)syncTimer {
  const BOOL live = self.animates && ready_ &&
                    (std::holds_alternative<fala::CardListening>(picture_.card) ||
                     std::holds_alternative<fala::CardWriting>(picture_.card));
  if (live && timer_ == nil) {
    __weak FalaHudView* weak = self;
    timer_ = [NSTimer scheduledTimerWithTimeInterval:1.0 / 30.0
                                             repeats:YES
                                               block:^(NSTimer*) {
                                                 [weak setNeedsDisplay:YES];
                                               }];
  } else if (!live && timer_ != nil) {
    [timer_ invalidate];
    timer_ = nil;
  }
}

- (CGFloat)pulse {
  if (!self.animates || reduceMotion()) {
    return 0;
  }
  return pulseAmount(CACurrentMediaTime());
}

- (NSSize)fittedSize {
  return NSMakeSize(ui::kHudW, [self paintHud:NO] + 14);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  prepare();
  wipe(self.bounds);
  FalaFill(FalaRound(self.bounds, ui::kHudRadius), ui::Notch());
  action_ = NSZeroRect;
  actionIdent_ = 0;
  retry_ = NO;
  if (!ready_) {
    return;
  }
  [self paintHud:YES];
}

- (CGFloat)paintHud:(BOOL)draw {
  const CGFloat left = 16;
  const CGFloat right = ui::kHudW - 16;
  const CGFloat width = right - left;
  const CGFloat gap = 10;
  CGFloat y = 14;
  NSFont* line = FalaSans(13, 400);
  NSFont* phrase = FalaSans(15, 500);
  if (const auto* listening = std::get_if<fala::CardListening>(&picture_.card)) {
    const auto paint = fala::paint_card(picture_);
    Header header;
    header.fold = YES;
    header.name = @"Ouvindo";
    header.meta = utf(paint.meta);
    header.metaSinal = std::holds_alternative<fala::RemainingLeft>(listening->remaining);
    header.pulse = draw ? [self pulse] : 0;
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 18 + gap;
    if (draw) {
      drawWave(left, y, width, 28, ui::kHudBars, 24, self.levels);
    }
    y += 28 + gap;
    if (draw) {
      FalaText(@"Fale a sua tomada.", left, y, 18, line, ui::CardInk2(), 0);
    }
    return y + 18;
  }
  if (std::holds_alternative<fala::CardWriting>(picture_.card)) {
    Header header;
    header.fold = YES;
    header.name = @"Escrevendo";
    header.hintKey = @"esc";
    header.hintText = @"cancela";
    header.pulse = draw ? [self pulse] : 0;
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 20 + gap;
    if (draw) {
      drawSkeleton(left, y, width, skeletonFade(self.animates));
    }
    y += 31 + gap;
    if (draw) {
      FalaText(@"O texto entra no campo ativo.", left, y, 18, line, ui::CardInk2(), 0);
    }
    return y + 18;
  }
  const auto* idle = std::get_if<fala::CardIdle>(&picture_.card);
  if (idle == nullptr) {
    return y;
  }
  const fala::Notice& notice = idle->notice;
  Header header;
  header.fold = YES;
  if (std::holds_alternative<fala::NoticeDelivered>(notice)) {
    header.mark = Mark::seal;
    header.name = @"Entregue";
    header.meta = @"no campo ativo";
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 18 + gap;
    if (draw) {
      NSString* text = picture_.front.empty() ? @"" : utf(picture_.front.front().text.value());
      FalaText(FalaFit(text, phrase, width, 0), left, y, 21, phrase, ui::CardInk(), 0);
    }
    return y + 21;
  }
  if (std::holds_alternative<fala::NoticeHeld>(notice) || std::holds_alternative<fala::NoticeColaDidNotEnter>(notice)) {
    header.mark = Mark::tray;
    header.name = @"Guardada";
    header.meta = @"não entrou";
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 18 + gap;
    if (draw) {
      if (const auto* held = std::get_if<fala::NoticeHeld>(&notice)) {
        actionIdent_ = held->clip;
      } else {
        actionIdent_ = std::get<fala::NoticeColaDidNotEnter>(notice).clip;
      }
      action_ = drawCopyButton(right, y, 16, actionIdent_ != 0 && self.copiedIdent == actionIdent_);
      NSString* text = FalaFit(@"O texto ficou na bandeja.", line, NSMinX(action_) - 12 - left, 0);
      FalaText(text, left, y + 7, 18, line, ui::CardInk2(), 0);
    }
    return y + 32;
  }
  if (const auto* discarded = std::get_if<fala::NoticeDiscarded>(&notice)) {
    header.mark = Mark::cross;
    header.name = @"Descartada";
    header.meta = discarded->why == fala::DiscardWhy::empty_audio    ? @"áudio vazio"
                  : discarded->why == fala::DiscardWhy::model_failed ? @"modelo"
                                                                     : @"Esc";
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 18 + gap;
    if (draw) {
      FalaText(@"Nada entrou no campo ativo.", left, y, 18, line, ui::CardInk2(), 0);
    }
    y += 18;
    if (discarded->why == fala::DiscardWhy::model_failed) {
      y += gap;
      if (draw) {
        action_ = drawOutlineButton(@"Tentar de novo", left, y, 12);
        retry_ = YES;
      }
      y += 32;
    }
    return y;
  }
  if (std::holds_alternative<fala::NoticePassword>(notice)) {
    header.mark = Mark::lock;
    header.name = @"Campo de senha";
    header.meta = @"sem tomada";
    if (draw) {
      drawHeader(header, left, right, y);
    }
    y += 18 + gap;
    if (draw) {
      FalaText(@"O Fala! não abre tomada aqui.", left, y, 21, phrase, ui::CardInk(), 0);
    }
    return y + 21;
  }
  return y;
}

// O painel não ativa o app. A vista aceita o primeiro clique e fica com o mouseDown, para o mouseUp chegar aqui.
- (BOOL)acceptsFirstMouse:(NSEvent*)event {
  (void)event;
  return YES;
}

- (void)mouseDown:(NSEvent*)event {
  (void)event;
}

- (void)mouseUp:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  const NSRect subir = NSMakeRect(ui::kHudW - 16 - 26, 6, 32, 32);
  if (NSPointInRect(point, subir) && self.onFold != nil) {
    self.onFold();
    return;
  }
  if (!NSPointInRect(point, action_)) {
    return;
  }
  if (retry_ && self.onRetry != nil) {
    self.onRetry();
    return;
  }
  if (actionIdent_ != 0 && self.onCopy != nil) {
    self.onCopy(actionIdent_);
  }
}

@end
