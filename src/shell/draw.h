#pragma once

#import <AppKit/AppKit.h>

// Desenho comum do cartão e da bandeja. A vista é flipped: a origem fica no topo.

NSFont* FalaFont(CGFloat size, CGFloat cssWeight, BOOL serif, BOOL tabular);
CGFloat FalaTextY(NSFont* font, CGFloat boxY, CGFloat lineHeight);
CGSize FalaMeasure(NSString* text, NSFont* font, CGFloat tracking);
// Devolve o texto inteiro se ele couber na largura. Senão corta e termina com reticências.
NSString* FalaFit(NSString* text, NSFont* font, CGFloat width, CGFloat tracking);
void FalaDrawText(NSString* text, CGFloat x, CGFloat boxY, NSFont* font, NSColor* color, CGFloat lineHeight,
                  CGFloat tracking);
void FalaDrawCentered(NSString* text, NSRect box, NSFont* font, NSColor* color, CGFloat tracking);
NSString* FalaKeyName(uint64_t key);
NSArray<NSString*>* FalaWrap(NSString* text, NSFont* font, CGFloat width, CGFloat tracking);
NSArray<NSString*>* FalaBalance(NSString* text, NSFont* font, CGFloat width, CGFloat tracking);
void FalaPrepare(CGContextRef context);

// O teste visual liga o registro. Fora dele, desenhar não grava nada.
void FalaTextLogBegin(void);
NSString* FalaTextLogJSON(void);
void FalaTextLogEnd(void);

NSBezierPath* FalaBottomRound(NSRect rect, CGFloat radius);
NSBezierPath* FalaRound(NSRect rect, CGFloat radius);
void FalaFill(NSBezierPath* path, NSColor* color);
void FalaFillRect(NSRect rect, NSColor* color);
void FalaStroke(NSBezierPath* path, NSColor* color, CGFloat width);

NSRect FalaDrawChrome(NSRect bounds, NSString* side);
void FalaTraffic(CGFloat x, CGFloat y);
void FalaCheck(NSRect box);
void FalaLock(NSRect box);
void FalaCopyIcon(NSRect box);
void FalaTrashIcon(NSRect box);
void FalaMicIcon(NSRect box);
void FalaAccessIcon(NSRect box);
void FalaKeyboardIcon(NSRect box);
void FalaDownloadIcon(NSRect box);
