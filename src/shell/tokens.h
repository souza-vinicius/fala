#pragma once

#import <AppKit/AppKit.h>

// Tokens do protótipo: :root por volta da linha 46, .notch por volta da 241,
// .tray-window e .fala-window por volta da 674.

namespace fala_ui {

inline NSColor* Srgb(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
  return [NSColor colorWithSRGBRed:red green:green blue:blue alpha:alpha];
}

inline NSColor* Hex(unsigned hex, CGFloat alpha = 1) {
  return Srgb(((hex >> 16) & 255) / 255.0, ((hex >> 8) & 255) / 255.0, (hex & 255) / 255.0, alpha);
}

inline NSColor* Notch() { return Hex(0x050607); }
inline NSColor* Cream() { return Hex(0xF3EEE4); }
inline NSColor* TitleInk() { return Hex(0xF4EFE5); }
inline NSColor* Ember() { return Hex(0xED6A43); }
inline NSColor* EmberStrong() { return Hex(0xF07A52); }
inline NSColor* EmberSoft() { return Hex(0xED6A43, 0.16); }
inline NSColor* Paper() { return Hex(0xF7F1E5); }
inline NSColor* Titlebar() { return Hex(0xF0E9DB); }
inline NSColor* TitlebarLine() { return Hex(0xDCD5C7); }
inline NSColor* Heading() { return Hex(0x241F19); }
inline NSColor* PaperLine() { return Hex(0x2B241A, 0.10); }
inline NSColor* WindowBorder() { return Hex(0x000000, 0.28); }
inline NSColor* Lens() { return Hex(0x171B1E); }
inline NSColor* ButtonInk() { return Hex(0x181512); }
inline NSColor* SnipText() { return Hex(0xECE6DA); }
inline NSColor* TrayText() { return Hex(0x2F2A22); }
inline NSColor* TrayMeta() { return Hex(0x938876); }
inline NSColor* TraySub() { return Hex(0x74695A); }
inline NSColor* ChipInk() { return Hex(0x6D6354); }
inline NSColor* KeyInk() { return Hex(0x4B4337); }
inline NSColor* FineInk() { return Hex(0x9B907E); }
inline NSColor* SideInk() { return Hex(0x958A78); }
inline NSColor* EmptyTitle() { return Hex(0x4A4237); }
inline NSColor* EmptySub() { return Hex(0x948976); }
inline NSColor* IconInk() { return Hex(0x8B8172); }
inline NSColor* Brand() { return Hex(0x1C1A17); }
inline NSColor* BadgeInk() { return Hex(0x191410); }
inline NSColor* ShortcutBar() { return Hex(0xEFE7D8); }
inline NSColor* Keycap() { return Hex(0xFBF7EE); }
inline NSColor* ChipFill() { return Hex(0x342C20, 0.07); }
inline NSColor* MeterTrack() { return Hex(0x342C20, 0.11); }
inline NSColor* TrafficRed() { return Hex(0xDF665C); }
inline NSColor* TrafficYellow() { return Hex(0xD9A441); }
inline NSColor* TrafficGreen() { return Hex(0x7FAB6C); }

constexpr CGFloat kCardRadius = 11;
constexpr CGFloat kWindowRadius = 12;
constexpr CGFloat kCardPadX = 20;
constexpr CGFloat kCardPadTop = 33;
constexpr CGFloat kCardPadBottom = 13;
constexpr CGFloat kCardGap = 8;
constexpr CGFloat kHead = 16;
constexpr CGFloat kTransition = 0.30;
constexpr CGFloat kEaseX1 = 0.22;
constexpr CGFloat kEaseY1 = 0.85;
constexpr CGFloat kEaseX2 = 0.24;
constexpr CGFloat kEaseY2 = 1;
constexpr CGFloat kShadowY = 9;
constexpr CGFloat kShadowBlur = 24;
constexpr CGFloat kShadowAlpha = 0.30;
constexpr CGFloat kPulse = 1.6;
constexpr CGFloat kTyping = 1.05;
constexpr NSTimeInterval kPastedSeconds = 2.2;

constexpr CGFloat kIdleW = 172;
constexpr CGFloat kIdleH = 28;
constexpr CGFloat kListenW = 402;
constexpr CGFloat kListenH = 104;
constexpr CGFloat kWriteW = 372;
constexpr CGFloat kWriteH = 96;
constexpr CGFloat kDeliveredW = 404;
constexpr CGFloat kDeliveredH = 112;
constexpr CGFloat kHeldW = 424;
constexpr CGFloat kHeldH = 118;
constexpr CGFloat kDiscardW = 372;
constexpr CGFloat kDiscardH = 108;
constexpr CGFloat kPasswordW = 392;
constexpr CGFloat kPasswordH = 112;
constexpr CGFloat kSnipsW = 452;
constexpr CGFloat kSnipsH = 214;
constexpr CGFloat kDownloadW = 374;
constexpr CGFloat kPermsW = 424;
constexpr CGFloat kTrayW = 474;
constexpr CGFloat kTitlebar = 37;
constexpr CGFloat kBorder = 1;

}  // namespace fala_ui
