#pragma once

#import <AppKit/AppKit.h>

// Tokens da direção Sinal. A fonte é docs/referencia/sinal.html: o :root traz as cores
// claras, :root[data-tema="escuro"] as escuras, e cada classe traz tamanho e raio.

namespace fala_ui {

inline NSColor* Srgb(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
  return [NSColor colorWithSRGBRed:red green:green blue:blue alpha:alpha];
}

inline NSColor* Hex(unsigned hex, CGFloat alpha = 1) {
  return Srgb(((hex >> 16) & 255) / 255.0, ((hex >> 8) & 255) / 255.0, (hex & 255) / 255.0, alpha);
}

inline NSColor* White(CGFloat alpha) { return Srgb(1, 1, 1, alpha); }

// O cartão, o HUD e o painel da barra: sempre pretos.
inline NSColor* Notch() { return Hex(0x000000); }
inline NSColor* Lens() { return Hex(0x15181B); }
inline NSColor* Sinal() { return Hex(0xCDEF5A); }
inline NSColor* SinalSoft() { return Hex(0xCDEF5A, 0.2); }
inline NSColor* SinalFlash(CGFloat alpha) { return Hex(0xCDEF5A, alpha); }
inline NSColor* CardInk() { return Hex(0xF5F5F4); }
inline NSColor* CardInk2() { return White(0.72); }
inline NSColor* CardInk3() { return White(0.62); }
inline NSColor* CardInk4() { return White(0.55); }
inline NSColor* CardFaded() { return White(0.86); }
inline NSColor* CardRow() { return White(0.07); }
inline NSColor* CardRule() { return White(0.10); }
inline NSColor* CardKey() { return White(0.12); }
inline NSColor* CardTrack() { return White(0.14); }
inline NSColor* CardHeard() { return White(0.60); }
inline NSColor* CardSkeleton() { return White(0.18); }
inline NSColor* CardBorder() { return White(0.22); }
inline NSColor* CardBorderStrong() { return White(0.24); }
inline NSColor* ButtonInk() { return Hex(0x0A0A0A); }
inline NSColor* MenuGround() { return Hex(0x141517); }

// As janelas seguem o modo do macOS.
struct Paper {
  NSColor* window;
  NSColor* outline;
  NSColor* control;
  NSColor* ink;
  NSColor* ink2;
  NSColor* ink3;
  NSColor* count;
  NSColor* rule;
  NSColor* ruleRow;
  NSColor* track;
  NSColor* slot;
  NSColor* hover;
  NSColor* foot;
  NSColor* border;
  NSColor* tile;
  NSColor* box;
  NSColor* boxInk;
  NSColor* toggle;
  NSColor* knob;
  NSColor* primary;
  NSColor* primaryInk;
  NSColor* disabled;
  NSColor* disabledInk;
  NSColor* notice;
  NSColor* noticeInk;
  NSColor* item;
};

inline Paper PaperFor(BOOL dark) {
  if (dark) {
    return Paper{Hex(0x1D1D1F), White(0.10),     Hex(0x2A2A2D), Hex(0xF2F2F0), Hex(0xA6A6A0), Hex(0x8E8E88),
                 Hex(0xD0D0CA), Hex(0x2E2E31),   Hex(0x2A2A2D), Hex(0x38383B), Hex(0x3A3A3D), Hex(0x27272A),
                 Hex(0x222224), Hex(0x3D3D40),   Hex(0x2A2A2D), Hex(0x2A2A2D), Hex(0xE0E0DB), Hex(0x4A4A4D),
                 Hex(0xE6E6E3), Hex(0xF2F2F0),   Hex(0x161616), Hex(0x2C2C2F), Hex(0x6E6E69), Hex(0xF2F2F0),
                 Hex(0x161616), Hex(0xF2F2F0)};
  }
  return Paper{Hex(0xFFFFFF), Srgb(0, 0, 0, 0.10), Hex(0xFFFFFF), Hex(0x161616), Hex(0x5E5E5A), Hex(0x6B6B65),
               Hex(0x3A3A36), Hex(0xEEEEEA),       Hex(0xF0F0EC), Hex(0xECECE8), Hex(0xE7E7E3), Hex(0xF6F6F3),
               Hex(0xFAFAF8), Hex(0xDADAD5),       Hex(0xF2F2EF), Hex(0xF4F4F2), Hex(0x2A2A27), Hex(0xDCDCD7),
               Hex(0xFFFFFF), Hex(0x161616),       Hex(0xFFFFFF), Hex(0xEBEBE7), Hex(0x8E8E89), Hex(0x161616),
               Hex(0xF5F5F4), Hex(0x161616)};
}

inline BOOL IsDark(NSView* view) {
  NSAppearance* appearance = view.effectiveAppearance;
  NSAppearanceName match =
      [appearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
  return [match isEqualToString:NSAppearanceNameDarkAqua];
}

inline NSColor* TrafficRed() { return Hex(0xFF5F57); }
inline NSColor* TrafficYellow() { return Hex(0xFEBC2E); }
inline NSColor* TrafficGreen() { return Hex(0x28C840); }

// Cartão do notch. O elemento inclui os ombros, 12 pt de cada lado do corpo.
constexpr CGFloat kShoulder = 12;
constexpr CGFloat kCardBodyW = 360;
constexpr CGFloat kCardW = kCardBodyW + 2 * kShoulder;
constexpr CGFloat kCardPadX = 18;
constexpr CGFloat kCardPadTop = 42;
constexpr CGFloat kCardPadBottom = 16;
constexpr CGFloat kCardGap = 12;
constexpr CGFloat kCardRadius = 24;
// A referência desenha um notch de 32 pt. Num notch mais alto, o conteúdo desce a diferença.
constexpr CGFloat kNotchH = 32;
constexpr CGFloat kLensSize = 8;
constexpr CGFloat kLensTop = 12;

// Cartão ocioso.
constexpr CGFloat kIdleShoulder = 10;
constexpr CGFloat kIdleBodyW = 210;
constexpr CGFloat kIdleW = kIdleBodyW + 2 * kIdleShoulder;
constexpr CGFloat kIdleH = 34;
constexpr CGFloat kIdleRadius = 14;

// HUD e painel da barra.
constexpr CGFloat kHudW = 300;
constexpr CGFloat kHudRadius = 16;
constexpr CGFloat kMenuW = 290;
constexpr CGFloat kMenuRadius = 14;

// Janelas.
constexpr CGFloat kWindowRadius = 14;
constexpr CGFloat kTrayW = 520;
constexpr CGFloat kStepW = 400;
constexpr CGFloat kStepH = 480;

// Onda de Ouvindo.
constexpr int kCardBars = 40;
constexpr int kHudBars = 34;

// Movimento.
constexpr CGFloat kTransition = 0.30;
constexpr CGFloat kEaseX1 = 0.22;
constexpr CGFloat kEaseY1 = 0.85;
constexpr CGFloat kEaseX2 = 0.24;
constexpr CGFloat kEaseY2 = 1;
constexpr CGFloat kShadowY = 18;
constexpr CGFloat kShadowBlur = 40;
constexpr CGFloat kShadowAlpha = 0.28;
constexpr CGFloat kPulse = 1.6;
constexpr CGFloat kSkeleton = 1.8;
constexpr NSTimeInterval kPastedSeconds = 2.2;

}  // namespace fala_ui
