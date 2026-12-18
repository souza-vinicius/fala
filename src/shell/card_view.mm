#import "shell/card_view.h"

#import "shell/draw.h"
#import "shell/tokens.h"
#import "surfaces/gate.hpp"
#import "surfaces/notch.hpp"

#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>

#include "fala/limits.hpp"

#include <algorithm>
#include <cmath>
#include <string>
#include <vector>

namespace {

NSString* utf(const char* text) {
  if (text == nullptr || text[0] == '\0') {
    return @"";
  }
  return [NSString stringWithUTF8String:text] ?: @"";
}

NSString* utf(const std::string& text) { return utf(text.c_str()); }

NSColor* alpha(NSColor* color, CGFloat value) { return [color colorWithAlphaComponent:value]; }

void wipe(NSRect bounds) {
  [NSColor.clearColor set];
  NSRectFillUsingOperation(bounds, NSCompositingOperationCopy);
}

void prepare() {
  if (NSGraphicsContext.currentContext.CGContext != nil) {
    FalaPrepare(NSGraphicsContext.currentContext.CGContext);
  }
}

const fala::Notice* noticeOf(const fala::Picture& picture) {
  if (const auto* idle = std::get_if<fala::CardIdle>(&picture.card)) {
    return &idle->notice;
  }
  return nullptr;
}

NSString* shortcutName(const std::set<fala::Key>& keys) {
  if (keys.count(fala::Key{kVK_RightOption}) != 0 || keys.empty()) {
    return @"Option direita";
  }
  if (keys.size() == 1) {
    return FalaKeyName(keys.begin()->value);
  }
  return @"Option direita";
}

void dot(NSRect rect, NSColor* color, CGFloat opacity, CGFloat scale) {
  if (scale != 1) {
    const CGFloat dx = NSWidth(rect) * (1 - scale) / 2;
    const CGFloat dy = NSHeight(rect) * (1 - scale) / 2;
    rect = NSInsetRect(rect, dx, dy);
  }
  [alpha(color, color.alphaComponent * opacity) setFill];
  [[NSBezierPath bezierPathWithOvalInRect:rect] fill];
}

CGFloat pulseAmount(CFTimeInterval time) {
  const double turn = std::fmod(time, fala_ui::kPulse) / fala_ui::kPulse;
  return 0.5 - 0.5 * std::cos(turn * 2 * M_PI);
}

struct ColaHit {
  NSRect rect{};
  std::uint64_t ident = 0;
};

struct LineHit {
  NSRect rect{};
  fala::Blocker blocker = fala::Blocker::model;
};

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

NSSize cardSize(const fala::Picture& picture) {
  using namespace fala_ui;
  if (std::holds_alternative<fala::CardListening>(picture.card)) {
    return NSMakeSize(kListenW, kListenH);
  }
  if (std::holds_alternative<fala::CardWriting>(picture.card)) {
    return NSMakeSize(kWriteW, kWriteH);
  }
  const fala::Notice* notice = noticeOf(picture);
  if (notice == nullptr || std::holds_alternative<fala::NoticeNone>(*notice)) {
    return picture.front.empty() ? NSMakeSize(kIdleW, kIdleH) : NSMakeSize(kSnipsW, kSnipsH);
  }
  if (std::holds_alternative<fala::NoticeDelivered>(*notice)) {
    return NSMakeSize(kDeliveredW, kDeliveredH);
  }
  if (std::holds_alternative<fala::NoticeHeld>(*notice) ||
      std::holds_alternative<fala::NoticeColaDidNotEnter>(*notice)) {
    return NSMakeSize(kHeldW, kHeldH);
  }
  if (std::holds_alternative<fala::NoticePassword>(*notice)) {
    return NSMakeSize(kPasswordW, kPasswordH);
  }
  return NSMakeSize(kDiscardW, kDiscardH);
}

void drawButton(NSRect rect, NSString* title, NSFont* font, NSColor* fill, NSColor* ink, CGFloat radius,
                NSColor* border) {
  FalaFill(FalaRound(rect, radius), fill);
  if (border != nil) {
    FalaStroke(FalaRound(NSInsetRect(rect, 0.5, 0.5), std::max(0.0, radius - 0.5)), border, 1);
  }
  FalaDrawCentered(title, rect, font, ink, 0);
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

- (NSSize)fittedSize {
  NSSize size = ready_ ? cardSize(picture_) : NSMakeSize(fala_ui::kIdleW, fala_ui::kIdleH);
  size.height += self.contentShift;
  return size;
}

- (CGFloat)dy {
  return self.contentShift;
}

- (BOOL)wantsPulse {
  return std::holds_alternative<fala::CardListening>(picture_.card);
}

- (BOOL)wantsTyping {
  return std::holds_alternative<fala::CardWriting>(picture_.card);
}

- (void)syncTimer {
  const BOOL live = self.animates && ready_ && ([self wantsPulse] || [self wantsTyping]);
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

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  prepare();
  wipe(self.bounds);
  cola_.clear();
  FalaFill(FalaBottomRound(self.bounds, fala_ui::kCardRadius), fala_ui::Notch());
  if (!ready_) {
    [self drawLens];
    return;
  }
  if (std::holds_alternative<fala::CardListening>(picture_.card)) {
    [self drawListening];
    return;
  }
  if (std::holds_alternative<fala::CardWriting>(picture_.card)) {
    [self drawWriting];
    return;
  }
  const fala::Notice* notice = noticeOf(picture_);
  if (notice == nullptr || std::holds_alternative<fala::NoticeNone>(*notice)) {
    if (picture_.front.empty()) {
      [self drawLens];
    } else {
      [self drawSnippets];
    }
    return;
  }
  if (std::holds_alternative<fala::NoticePassword>(*notice)) {
    [self drawPassword];
    return;
  }
  if (std::holds_alternative<fala::NoticeDelivered>(*notice)) {
    [self drawDelivered];
    return;
  }
  if (std::holds_alternative<fala::NoticeHeld>(*notice) ||
      std::holds_alternative<fala::NoticeColaDidNotEnter>(*notice)) {
    [self drawHeld];
    return;
  }
  [self drawDiscarded];
}

- (void)drawLens {
  const CGFloat center = NSMidX(self.bounds);
  const BOOL prototype = std::abs(NSWidth(self.bounds) - fala_ui::kIdleW) < 0.5 &&
                         std::abs(NSHeight(self.bounds) - fala_ui::kIdleH) < 0.5;
  if (self.showsLens) {
    const NSRect lens = prototype ? NSMakeRect(69, 11, 5, 5) : NSMakeRect(center - 17, 11, 5, 5);
    [fala_ui::Lens() setFill];
    [[NSBezierPath bezierPathWithOvalInRect:lens] fill];
    FalaStroke([NSBezierPath bezierPathWithOvalInRect:NSInsetRect(lens, 0.5, 0.5)],
               [NSColor colorWithSRGBRed:1 green:1 blue:1 alpha:0.055], 1);
  }
  const NSRect avail = prototype ? NSMakeRect(83.5, 15, 5, 5) : NSMakeRect(center - 2.5, NSMidY(self.bounds) - 2.5, 5, 5);
  [alpha(fala_ui::Ember(), 0.92) setFill];
  [[NSBezierPath bezierPathWithOvalInRect:avail] fill];
}

- (void)drawHeadDot:(BOOL)muted pulse:(BOOL)pulse {
  CGFloat opacity = 1;
  CGFloat scale = 1;
  if (pulse && self.animates) {
    const CGFloat amount = pulseAmount(CACurrentMediaTime());
    opacity = 1 - amount * 0.55;
    scale = 1 - amount * 0.22;
  }
  NSColor* color = muted ? alpha(fala_ui::Cream(), 0.34) : fala_ui::Ember();
  NSRect mark = NSMakeRect(20, 38 + [self dy], 6, 6);
  if (!muted) {
    mark = NSInsetRect(mark, -0.05, -0.05);
  }
  dot(mark, color, opacity, scale);
}

- (void)drawTitle:(NSString*)title x:(CGFloat)x {
  FalaDrawText(title, x, 32.5 + [self dy], FalaFont(13, 600, NO, NO), fala_ui::TitleInk(), 16, 0.065);
}

- (void)drawMeta:(NSString*)text ember:(BOOL)ember {
  if (text.length == 0) {
    return;
  }
  NSFont* font = FalaFont(11.5, 400, NO, YES);
  NSColor* color = ember ? fala_ui::Ember() : alpha(fala_ui::Cream(), 0.54);
  const CGFloat width = FalaMeasure(text, font, 0).width;
  const CGFloat right = NSWidth(self.bounds) - fala_ui::kCardPadX;
  FalaDrawText(text, right - width, 34.5 + [self dy], font, color, 13, 0);
}

- (void)drawFootLeft:(NSString*)left right:(NSString*)right {
  if (left.length == 0 && right.length == 0) {
    return;
  }
  NSFont* font = FalaFont(10, 400, NO, NO);
  NSColor* ink = alpha(fala_ui::Cream(), 89.0 / 255.0);
  const CGFloat y = 85.13 + [self dy];
  if (left.length != 0) {
    FalaDrawText(left, 20, y, font, ink, 12, 0.2);
  }
  if (right.length != 0) {
    const CGFloat width = FalaMeasure(right, font, 0.2).width;
    FalaDrawText(right, NSWidth(self.bounds) - 20 - width, y, font, ink, 12, 0.2);
  }
}

- (void)drawLine:(NSString*)text x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width {
  (void)width;
  if (text.length == 0) {
    return;
  }
  FalaDrawText(text, x, y - 0.5 + [self dy], FalaFont(12.5, 400, NO, NO), alpha(fala_ui::Cream(), 0.84), 18.125, 0);
}

- (void)drawListening {
  const auto paint = fala::paint_card(picture_);
  const auto* listening = std::get_if<fala::CardListening>(&picture_.card);
  [self drawHeadDot:NO pulse:YES];
  [self drawTitle:utf(paint.line) x:34];
  const BOOL remain = paint.meta.rfind("faltam", 0) == 0;
  [self drawMeta:utf(paint.meta) ember:remain];
  [self drawLine:utf(paint.phrase) x:20 y:57 width:NSWidth(self.bounds) - 40];
  const CGFloat width = NSWidth(self.bounds) - 40;
  const NSRect track = NSMakeRect(20, NSHeight(self.bounds) - 15, width, 2);
  FalaFill(FalaRound(track, 1), [NSColor colorWithSRGBRed:1 green:1 blue:1 alpha:0.10]);
  const double heard = listening == nullptr ? 0 : std::clamp(listening->heard, 0.0, 1.0);
  NSRect fill = track;
  fill.size.width *= heard;
  if (fill.size.width > 0.5) {
    FalaFill(FalaRound(fill, 1), fala_ui::Ember());
  }
}

- (void)drawWriting {
  const auto paint = fala::paint_card(picture_);
  [self drawHeadDot:NO pulse:YES];
  [self drawTitle:utf(paint.line) x:34];
  [self drawTyping];
  [self drawLine:utf(paint.phrase) x:20 y:57 width:NSWidth(self.bounds) - 40];
}

- (void)drawTyping {
  const CGFloat y = 42 + [self dy];
  const CGFloat x0 = NSWidth(self.bounds) - 20 - 18;
  for (int index = 0; index < 3; ++index) {
    CGFloat opacity = 1;
    CGFloat dy = 0;
    if (self.animates) {
      const double shift = index * 0.14;
      const double turn = std::fmod(CACurrentMediaTime() - shift + fala_ui::kTyping, fala_ui::kTyping) / fala_ui::kTyping;
      const double amount = 0.5 - 0.5 * std::cos(turn * 2 * M_PI);
      opacity = 0.3 + amount * 0.65;
      dy = -amount;
    }
    NSRect mark = NSMakeRect(x0 + index * 7, y + dy, 4, 4);
    [alpha(fala_ui::Cream(), 0.55 * opacity) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:mark] fill];
  }
}

- (void)drawDelivered {
  const auto paint = fala::paint_card(picture_);
  FalaCheck(NSMakeRect(20, 33.5 + [self dy], 15, 15));
  [self drawTitle:utf(paint.line) x:43];
  [self drawMeta:utf(paint.meta) ember:NO];
  [self drawLine:utf(paint.phrase) x:20 y:57 width:NSWidth(self.bounds) - 40];
  [self drawFootLeft:utf(paint.foot_left) right:utf(paint.foot_right)];
}

- (void)drawHeld {
  const auto paint = fala::paint_card(picture_);
  const fala::Notice* notice = noticeOf(picture_);
  const auto* held = notice == nullptr ? nullptr : std::get_if<fala::NoticeHeld>(notice);
  [self drawHeadDot:YES pulse:NO];
  [self drawTitle:utf(paint.line) x:34];
  [self drawMeta:utf(paint.meta) ember:NO];
  NSFont* buttonFont = FalaFont(11.5, 600, NO, NO);
  const BOOL button = held != nullptr && paint.control != nullptr && paint.control[0] != '\0';
  CGFloat buttonW = 0;
  if (button) {
    buttonW = std::ceil(FalaMeasure(utf(paint.control), buttonFont, 0).width + 24);
  }
  const CGFloat lineW = NSWidth(self.bounds) - 40 - (button ? 13 + buttonW : 0);
  [self drawLine:utf(paint.phrase) x:20 y:57 width:lineW];
  if (!paint.sub.empty()) {
    FalaDrawText(utf(paint.sub), 20, 79.13 + [self dy], FalaFont(11.5, 400, NO, NO), alpha(fala_ui::Cream(), 0.47), 16.1, 0);
  }
  if (button) {
    const CGFloat copyH = 18.13 + (paint.sub.empty() ? 0 : 3 + 16.09);
    const NSRect rect = NSMakeRect(NSWidth(self.bounds) - 20 - buttonW, 57 + [self dy] + (copyH - 27) / 2, buttonW, 27);
    drawButton(rect, utf(paint.control), buttonFont, fala_ui::Cream(), fala_ui::ButtonInk(), 6, nil);
    cola_.push_back(ColaHit{rect, held->clip});
  }
}

- (void)drawDiscarded {
  const auto paint = fala::paint_card(picture_);
  [self drawHeadDot:YES pulse:NO];
  [self drawTitle:utf(paint.line) x:34];
  [self drawMeta:utf(paint.meta) ember:NO];
  const BOOL retry = paint.control != nullptr && paint.control[0] != '\0';
  [self drawLine:utf(paint.phrase) x:20 y:retry ? 58.5 : 57 width:NSWidth(self.bounds) - 40];
  if (!paint.sub.empty()) {
    FalaDrawText(utf(paint.sub), 20, 79.13 + [self dy], FalaFont(11.5, 400, NO, NO), alpha(fala_ui::Cream(), 0.47),
                 16.1, 0);
  }
  [self drawFootLeft:utf(paint.foot_left) right:utf(paint.foot_right)];
  if (retry) {
    NSFont* font = FalaFont(10.5, 550, NO, NO);
    NSString* title = utf(paint.control);
    const CGFloat buttonW = std::ceil(FalaMeasure(title, font, 0).width + 16);
    const NSRect rect = NSMakeRect(NSWidth(self.bounds) - 20 - buttonW, 64 + [self dy], buttonW, 22);
    NSColor* border = [NSColor colorWithSRGBRed:1 green:1 blue:1 alpha:0.16];
    drawButton(rect, title, font, NSColor.clearColor, alpha(fala_ui::Cream(), 0.8), 5, border);
  }
}

- (void)drawPassword {
  const auto paint = fala::paint_card(picture_);
  FalaLock(NSMakeRect(20, 33 + [self dy], 16, 16));
  [self drawTitle:utf(paint.line) x:44];
  [self drawMeta:utf(paint.meta) ember:NO];
  [self drawLine:utf(paint.phrase) x:20 y:57 width:NSWidth(self.bounds) - 40];
  if (!paint.sub.empty()) {
    FalaDrawText(utf(paint.sub), 20, 84.13 + [self dy], FalaFont(11.5, 400, NO, NO), alpha(fala_ui::Cream(), 0.47),
                 16.1, 0);
  }
}

- (void)drawSnippets {
  [self drawHeadDot:NO pulse:NO];
  [self drawTitle:@"Recortes" x:34];
  const auto shown = picture_.front.size();
  [self drawMeta:[NSString stringWithFormat:@"os %zu mais novos", shown] ember:NO];
  NSFont* textFont = FalaFont(11.5, 400, NO, NO);
  NSFont* buttonFont = FalaFont(10.5, 550, NO, NO);
  NSColor* row = [NSColor colorWithSRGBRed:1 green:1 blue:1 alpha:0.055];
  NSColor* border = [NSColor colorWithSRGBRed:1 green:1 blue:1 alpha:0.16];
  for (std::size_t index = 0; index < shown; ++index) {
    const BOOL pasted = self.pastedIdent != 0 && picture_.front[index].id == self.pastedIdent;
    NSString* label = pasted ? @"Colado" : @"cola";
    const CGFloat buttonW = std::ceil(FalaMeasure(label, buttonFont, 0).width + 16);
    const CGFloat y = 57 + [self dy] + static_cast<CGFloat>(index) * 41;
    const NSRect box = NSMakeRect(20, y, NSWidth(self.bounds) - 40, 36);
    FalaFill(FalaRound(box, 8), row);
    const CGFloat textY = y + (36 - 15.525) / 2;
    const NSRect button = NSMakeRect(NSMaxX(box) - 8 - buttonW, y + (36 - 22) / 2, buttonW, 22);
    FalaDrawText(FalaFit(utf(picture_.front[index].text.value()), textFont, NSMinX(button) - 10 - 30, 0), 30, textY,
                 textFont, fala_ui::SnipText(), 15.525, 0);
    if (pasted) {
      drawButton(button, label, buttonFont, fala_ui::EmberSoft(), fala_ui::EmberStrong(), 5, nil);
    } else {
      drawButton(button, label, buttonFont, NSColor.clearColor, alpha(fala_ui::Cream(), 0.8), 5, border);
      cola_.push_back(ColaHit{button, picture_.front[index].id});
    }
  }
  NSFont* foot = FalaFont(10, 400, NO, NO);
  NSColor* footInk = alpha(fala_ui::Cream(), 0.35);
  const auto total = picture_.tray_count != 0 ? picture_.tray_count : shown;
  NSString* left = [NSString stringWithFormat:@"%zu de %d · %d h", total, fala::kTetoClips, fala::kPrazoHours];
  FalaDrawText(left, 20, 184.5 + [self dy], foot, footInk, 12, 0.2);
  NSString* key = shortcutName(picture_.listen);
  const CGFloat keyW = FalaMeasure(key, foot, 0.2).width;
  FalaDrawText(key, NSWidth(self.bounds) - 20 - keyW, 184.5 + [self dy], foot, footInk, 12, 0.2);
}

- (void)mouseUp:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  for (const auto& hit : cola_) {
    if (NSPointInRect(point, hit.rect) && self.onCola != nil) {
      self.onCola(hit.ident);
      return;
    }
  }
  if (self.onTap != nil) {
    self.onTap();
  }
}

- (NSView*)hitTest:(NSPoint)point {
  return [super hitTest:point];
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
  const GateKind kind = gateKind(picture_);
  if (kind == GateKind::permissions) {
    return NSMakeSize(fala_ui::kPermsW, 325);
  }
  if (kind == GateKind::ready) {
    return NSMakeSize(fala_ui::kDownloadW, 331);
  }
  if (kind == GateKind::failed || kind == GateKind::model) {
    return NSMakeSize(fala_ui::kDownloadW, 301);
  }
  return NSMakeSize(fala_ui::kDownloadW, 290);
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
  const GateKind kind = gateKind(picture_);
  if (kind == GateKind::permissions) {
    [self drawPermissions];
    return;
  }
  [self drawDownload:kind];
}

- (void)drawMark:(NSString*)mark at:(NSPoint)origin {
  const NSRect badge = NSMakeRect(64, 99, 21, 21);
  [fala_ui::Ember() setFill];
  [[NSBezierPath bezierPathWithOvalInRect:badge] fill];
  FalaStroke([NSBezierPath bezierPathWithOvalInRect:NSInsetRect(badge, 1, 1)], fala_ui::Paper(), 2);
  FalaDrawText(mark, origin.x, origin.y, FalaFont(10, 700, NO, NO), fala_ui::BadgeInk(), 12, 0);
}

- (void)drawDownload:(GateKind)kind {
  close_ = FalaDrawChrome(self.bounds, @"MODELO LOCAL");
  const NSRect brand = NSMakeRect(27, 62, 52, 52);
  FalaFill(FalaRound(brand, 14), fala_ui::Brand());
  FalaStroke(FalaRound(NSInsetRect(brand, 0.5, 0.5), 13.5), [NSColor colorWithSRGBRed:1 green:1 blue:1 alpha:0.07], 1);
  FalaDrawText(@"f", 48.19, 67, FalaFont(30, 400, YES, NO), fala_ui::Hex(0xF5EFE3), 30, 0);
  FalaDrawText(@"PRIMEIRA TOMADA", 27, 133, FalaFont(9.5, 400, NO, NO), fala_ui::SideInk(), 12, 1.425);
  NSString* title = @"Preparando o Fala!";
  NSString* sub = @"O Fala! precisa do modelo neste Mac.";
  NSString* fine = @"Sem conta, sem áudio à mostra. Só o texto entra.";
  NSString* action = @"Baixar";
  CGFloat actionY = 253.94;
  BOOL meter = NO;
  BOOL note = NO;
  if (kind == GateKind::fetching) {
    sub = @"Baixando o modelo para este Mac. Uma vez só.";
    meter = YES;
    action = @"";
  } else if (kind == GateKind::failed) {
    title = @"O download falhou";
    sub = @"O modelo não chegou ao Mac. Nada foi ativado.";
    fine = @"Verifique a conexão e tente de novo.";
    action = @"Tentar de novo";
    [self drawMark:@"!" at:NSMakePoint(72.66, 104.50)];
  } else if (kind == GateKind::ready) {
    title = @"Pronto para ouvir";
    sub = @"O modelo está neste Mac. A primeira tomada é sua.";
    note = YES;
    action = @"Começar";
    actionY = 283.94;
    [self drawMark:@"✓" at:NSMakePoint(69.88, 104.50)];
  }
  FalaDrawText(title, 27, 151, FalaFont(20, 650, NO, NO), fala_ui::Heading(), 23.2, -0.36);
  FalaDrawText(sub, 27, 182.19, FalaFont(12, 400, NO, NO), fala_ui::TraySub(), 18, 0);
  if (meter) {
    const auto* fetching = std::get_if<fala::GateFetching>(&picture_.gate);
    const double fraction = fetching == nullptr ? 0 : std::clamp(fetching->fraction, 0.0, 1.0);
    const NSRect track = NSMakeRect(27, 216, 320, 5);
    FalaFill(FalaRound(track, 2.5), fala_ui::MeterTrack());
    NSRect fill = track;
    fill.size.width *= fraction;
    if (fill.size.width > 0.5) {
      FalaFill(FalaRound(fill, 2.5), fala_ui::Ember());
    }
    NSString* percent = [NSString stringWithFormat:@"%d%%", (int)std::lround(fraction * 100.0)];
    NSFont* meta = FalaFont(10, 400, NO, YES);
    FalaDrawText(percent, 27, 228.19, meta, fala_ui::Hex(0x8A7F6E), 12, 0);
    if (fetching != nullptr && fetching->minutes > 0) {
      NSString* eta = fetching->minutes == 1
                          ? @"1 min restante"
                          : [NSString stringWithFormat:@"%d min restantes", fetching->minutes];
      const CGFloat width = FalaMeasure(eta, meta, 0).width;
      FalaDrawText(eta, 347 - width, 228.19, meta, fala_ui::Hex(0x8A7F6E), 12, 0);
    }
  }
  if (note) {
    const NSRect dot = NSMakeRect(27, 221, 5, 5);
    [fala_ui::Ember() setFill];
    [[NSBezierPath bezierPathWithOvalInRect:dot] fill];
    FalaDrawText(@"O modelo está pronto para ouvir.", 39, 216.19, FalaFont(11, 400, NO, NO), fala_ui::Hex(0x6E6455), 15,
                 0);
  }
  if (fine.length != 0 && kind != GateKind::ready) {
    const CGFloat fineY = kind == GateKind::fetching ? 254.19 : 213.19;
    FalaDrawText(fine, 27, fineY, FalaFont(9.5, 400, NO, NO), fala_ui::FineInk(), 14, 0);
  } else if (kind == GateKind::ready) {
    FalaDrawText(fine, 27, 243.19, FalaFont(9.5, 400, NO, NO), fala_ui::FineInk(), 14, 0);
  }
  if (action.length == 0) {
    return;
  }
  pull_ = NSMakeRect(27, actionY - 10, 320, 34);
  pullOn_ = YES;
  FalaFill(FalaRound(pull_, 7), fala_ui::Hex(0x211D17));
  NSFont* button = FalaFont(12, 600, NO, NO);
  const CGFloat width = FalaMeasure(action, button, 0).width;
  const CGFloat textX = kind == GateKind::ready ? 160.48 : (kind == GateKind::failed ? 143.36 : 27 + (320 - width) / 2);
  FalaDrawText(action, textX, actionY, button, fala_ui::Hex(0xF7F2E8), 14, 0);
}

- (void)drawPermissions {
  close_ = FalaDrawChrome(self.bounds, @"ACESSO");
  FalaDrawText(@"PRIMEIROS PASSOS", 25, 61, FalaFont(9.5, 400, NO, NO), fala_ui::SideInk(), 12, 1.425);
  FalaDrawText(@"Duas permissões, uma tomada.", 25, 79, FalaFont(20, 650, NO, NO), fala_ui::Heading(), 23.2, -0.36);
  FalaDrawText(@"Para ouvir, colar no campo ativo e ler a Option direita.", 25, 110.19, FalaFont(12, 400, NO, NO),
               fala_ui::TraySub(), 18, 0);
  const fala::Blocker rows[] = {fala::Blocker::microphone, fala::Blocker::accessibility};
  const char* names[] = {"Microfone", "Acessibilidade"};
  const char* helps[] = {"para ouvir a tomada", "para colar e ler a Option direita"};
  const CGFloat nameY[] = {158.19, 213.19};
  const CGFloat rowCenter[] = {171.5, 226.5};
  const CGFloat rules[] = {144, 199, 254};
  std::set<fala::Blocker> missing;
  if (const auto* blocked = std::get_if<fala::GateBlocked>(&picture_.gate)) {
    missing = blocked->missing;
  }
  int granted = 0;
  NSColor* iconBg = [NSColor colorWithSRGBRed:0x34 / 255.0 green:0x2C / 255.0 blue:0x20 / 255.0 alpha:0.07];
  for (int index = 0; index < 2; ++index) {
    const BOOL on = missing.count(rows[index]) == 0;
    if (on) {
      granted += 1;
    }
    const CGFloat y = nameY[index];
    const CGFloat center = rowCenter[index];
    const NSRect icon = NSMakeRect(25, center - 15, 30, 30);
    FalaFill(FalaRound(icon, 8), iconBg);
    switch (rows[index]) {
      case fala::Blocker::microphone:
        FalaMicIcon(icon);
        break;
      case fala::Blocker::accessibility:
        FalaAccessIcon(icon);
        break;
      case fala::Blocker::model:
        break;
    }
    FalaDrawText(utf(names[index]), 67, y, FalaFont(12.5, 600, NO, NO), fala_ui::Hex(0x2B261F), 16, 0);
    FalaDrawText(utf(helps[index]), 67, y + 16, FalaFont(10.5, 400, NO, NO), fala_ui::Hex(0x877C6B), 14, 0);
    const NSRect toggle = NSMakeRect(365, center - 10, 34, 20);
    FalaFill(FalaRound(toggle, 10), on ? fala_ui::Ember() : [NSColor colorWithSRGBRed:0x34 / 255.0 green:0x2C / 255.0
                                                                                      blue:0x20 / 255.0 alpha:0.22]);
    const NSRect knob = NSMakeRect(on ? 381 : 367, center - 8, 16, 16);
    FalaFill(FalaRound(NSOffsetRect(knob, 0, 1), 8), [NSColor colorWithSRGBRed:0 green:0 blue:0 alpha:0.16]);
    FalaFill(FalaRound(knob, 8), fala_ui::Hex(0xFFFDF8));
    lines_.push_back(LineHit{NSMakeRect(24, center - 27.5, 376, 55), rows[index]});
  }
  for (CGFloat rule : rules) {
    FalaFillRect(NSMakeRect(24, rule, 376, 1), fala_ui::PaperLine());
  }
  NSString* count = [NSString stringWithFormat:@"%d de 2 concedidas", granted];
  FalaDrawText(count, 25, 282.19, FalaFont(10, 400, NO, NO), fala_ui::Hex(0x8A7F6E), 12, 0);
  const BOOL enabled = granted == 2;
  NSFont* continuarFont = FalaFont(12, 600, NO, NO);
  NSString* continuar = @"Continuar";
  const CGFloat continuarW = FalaMeasure(continuar, continuarFont, 0).width;
  const CGFloat buttonW = continuarW + 28;
  const CGFloat buttonX = 399 - buttonW;
  pull_ = NSMakeRect(buttonX, 273, buttonW, 32);
  pullOn_ = enabled;
  if (enabled) {
    FalaFill(FalaRound(pull_, 7), fala_ui::Hex(0x211D17));
  } else {
    FalaFill(FalaRound(pull_, 7), [NSColor colorWithSRGBRed:0x34 / 255.0 green:0x2C / 255.0 blue:0x20 / 255.0 alpha:0.13]);
  }
  FalaDrawText(continuar, buttonX + 14, 280.69, continuarFont,
               enabled ? fala_ui::Hex(0xF7F2E8) : fala_ui::Hex(0x9D9280), 14, 0);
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
}

- (BOOL)isFlipped {
  return YES;
}

- (void)setPicture:(const fala::Picture&)picture {
  picture_ = picture;
  ready_ = YES;
  [self setNeedsDisplay:YES];
}

- (void)drawHudTyping {
  const CGFloat y = 19;
  const CGFloat x0 = NSWidth(self.bounds) - 13 - 18;
  for (int index = 0; index < 3; ++index) {
    CGFloat opacity = 1;
    CGFloat dy = 0;
    if (self.animates) {
      const double shift = index * 0.14;
      const double turn = std::fmod(CACurrentMediaTime() - shift + fala_ui::kTyping, fala_ui::kTyping) / fala_ui::kTyping;
      const double amount = 0.5 - 0.5 * std::cos(turn * 2 * M_PI);
      opacity = 0.3 + amount * 0.65;
      dy = -amount;
    }
    const NSRect mark = NSMakeRect(x0 + index * 7, y + dy, 4, 4);
    [alpha(fala_ui::Cream(), 0.55 * opacity) setFill];
    [[NSBezierPath bezierPathWithOvalInRect:mark] fill];
  }
}

- (void)drawStatusMark {
  const BOOL listening = std::holds_alternative<fala::CardListening>(picture_.card);
  const BOOL writing = std::holds_alternative<fala::CardWriting>(picture_.card);
  if (listening || writing) {
    CGFloat opacity = 1;
    CGFloat scale = 1;
    if (self.animates) {
      const CGFloat amount = pulseAmount(CACurrentMediaTime());
      opacity = 1 - amount * 0.55;
      scale = 1 - amount * 0.22;
    }
    dot(NSInsetRect(NSMakeRect(13, 16, 6, 6), -0.05, -0.05), fala_ui::Ember(), opacity, scale);
  }
  if (writing) {
    [self drawHudTyping];
  }
  const auto* idle = std::get_if<fala::CardIdle>(&picture_.card);
  if (idle == nullptr) {
    return;
  }
  if (std::holds_alternative<fala::NoticeDelivered>(idle->notice)) {
    FalaCheck(NSMakeRect(13, 11, 15, 15));
  } else if (std::holds_alternative<fala::NoticeHeld>(idle->notice) ||
             std::holds_alternative<fala::NoticeColaDidNotEnter>(idle->notice) ||
             std::holds_alternative<fala::NoticeDiscarded>(idle->notice)) {
    dot(NSMakeRect(13, 16, 6, 6), alpha(fala_ui::Cream(), 0.34), 1, 1);
  } else if (std::holds_alternative<fala::NoticePassword>(idle->notice)) {
    FalaLock(NSMakeRect(13, 11, 16, 16));
  }
}

- (NSSize)fittedSize {
  if (std::holds_alternative<fala::CardListening>(picture_.card)) {
    return NSMakeSize(238, 67);
  }
  if (std::holds_alternative<fala::CardWriting>(picture_.card)) {
    return NSMakeSize(238, 57);
  }
  if (const auto* idle = std::get_if<fala::CardIdle>(&picture_.card)) {
    if (std::holds_alternative<fala::NoticeHeld>(idle->notice) ||
        std::holds_alternative<fala::NoticeColaDidNotEnter>(idle->notice) ||
        (std::holds_alternative<fala::NoticeDiscarded>(idle->notice) &&
         std::get<fala::NoticeDiscarded>(idle->notice).why == fala::DiscardWhy::model_failed)) {
      return NSMakeSize(238, 89);
    }
    if (std::holds_alternative<fala::NoticePassword>(idle->notice)) {
      return NSMakeSize(238, 58);
    }
    return NSMakeSize(238, 57);
  }
  return NSMakeSize(238, 57);
}

- (void)drawRect:(NSRect)dirtyRect {
  (void)dirtyRect;
  FalaPrepare(NSGraphicsContext.currentContext.CGContext);
  FalaFill(FalaRound(self.bounds, 14), fala_ui::Notch());
  action_ = NSZeroRect;
  actionIdent_ = 0;
  retry_ = NO;
  if (!ready_) {
    return;
  }
  NSString* title = @"";
  NSString* meta = @"";
  NSString* line = @"";
  CGFloat titleX = 26;
  CGFloat titleY = 11;
  CGFloat lineY = 31;
  NSString* action = nil;
  if (const auto* listening = std::get_if<fala::CardListening>(&picture_.card)) {
    title = @"Ouvindo";
    if (std::holds_alternative<fala::RemainingLeft>(listening->remaining)) {
      const auto left = std::chrono::duration_cast<std::chrono::seconds>(std::get<fala::RemainingLeft>(listening->remaining).left);
      const auto seconds = std::max<long long>(0, static_cast<long long>(left.count()));
      meta = [NSString stringWithFormat:@"faltam %lld s", seconds];
    } else {
      meta = @"até 30 s";
    }
    line = @"Fale a sua tomada.";
    const NSRect track = NSMakeRect(13, 53, 212, 2);
    FalaFill(FalaRound(track, 1), [NSColor colorWithWhite:1 alpha:0.10]);
    NSRect fill = track;
    fill.size.width *= std::clamp(listening->heard, 0.0, 1.0);
    if (fill.size.width > 0.5) {
      FalaFill(FalaRound(fill, 1), fala_ui::Ember());
    }
  } else if (std::holds_alternative<fala::CardWriting>(picture_.card)) {
    title = @"Escrevendo";
    line = @"O texto entra no campo ativo.";
  } else if (const auto* idle = std::get_if<fala::CardIdle>(&picture_.card)) {
    if (std::holds_alternative<fala::NoticeDelivered>(idle->notice)) {
      title = @"Entregue";
      meta = @"no campo ativo";
      titleX = 35;
      if (!picture_.front.empty()) {
        line = utf(picture_.front.front().text.value());
      }
    } else if (std::holds_alternative<fala::NoticeHeld>(idle->notice) ||
               std::holds_alternative<fala::NoticeColaDidNotEnter>(idle->notice)) {
      title = @"Guardada";
      meta = @"não entrou";
      line = @"O texto ficou na bandeja.";
      action = @"cola";
      if (const auto* held = std::get_if<fala::NoticeHeld>(&idle->notice)) {
        actionIdent_ = held->clip;
      } else {
        actionIdent_ = std::get<fala::NoticeColaDidNotEnter>(idle->notice).clip;
      }
    } else if (const auto* discarded = std::get_if<fala::NoticeDiscarded>(&idle->notice)) {
      title = @"Descartada";
      line = @"Nada entrou no campo ativo.";
      if (discarded->why == fala::DiscardWhy::empty_audio) {
        meta = @"áudio vazio";
      } else if (discarded->why == fala::DiscardWhy::model_failed) {
        meta = @"modelo";
        action = @"Tentar de novo";
        retry_ = YES;
      } else {
        meta = @"Esc";
      }
    } else if (std::holds_alternative<fala::NoticePassword>(idle->notice)) {
      title = @"Campo de senha";
      meta = @"sem tomada";
      line = @"O Fala! não abre tomada aqui.";
      titleX = 36;
      titleY = 11.5;
      lineY = 32;
    }
  }
  [self drawStatusMark];
  FalaDrawText(title, titleX, titleY, FalaFont(12, 600, NO, NO), fala_ui::TitleInk(), 15, 0);
  if (meta.length > 0) {
    NSFont* metaFont = FalaFont(10.5, 400, NO, YES);
    const CGFloat width = FalaMeasure(meta, metaFont, 0).width;
    const CGFloat metaY = titleY > 11 ? 13 : 12.5;
    FalaDrawText(meta, 225 - width, metaY, metaFont, [NSColor colorWithSRGBRed:0xF3 / 255.0 green:0xEE / 255.0 blue:0xE4 / 255.0 alpha:128.0 / 255.0], 12, 0);
  }
  if (line.length > 0) {
    NSFont* lineFont = FalaFont(11, 400, NO, NO);
    FalaDrawText(FalaFit(line, lineFont, 225 - 13, 0), 13, lineY, lineFont,
                 [NSColor colorWithSRGBRed:0xF3 / 255.0 green:0xEE / 255.0 blue:0xE4 / 255.0 alpha:163.0 / 255.0], 13, 0);
  }
  if (action.length > 0) {
    NSFont* font = FalaFont(10.5, 400, NO, NO);
    const CGFloat width = FalaMeasure(action, font, 0).width;
    action_ = NSMakeRect(13, 54, width + 20, 24);
    FalaStroke(FalaRound(action_, 5), [NSColor colorWithWhite:1 alpha:0.16], 1);
    FalaDrawText(action, 23, 59.39, font,
                 [NSColor colorWithSRGBRed:0xF3 / 255.0 green:0xEE / 255.0 blue:0xE4 / 255.0 alpha:204.0 / 255.0], 12, 0);
  }
}

- (void)mouseUp:(NSEvent*)event {
  const NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
  if (!NSPointInRect(point, action_)) {
    return;
  }
  if (retry_ && self.onRetry != nil) {
    self.onRetry();
    return;
  }
  if (actionIdent_ != 0 && self.onCola != nil) {
    self.onCola(actionIdent_);
  }
}

@end
