#pragma once

#import <AppKit/AppKit.h>

// Desenho comum do cartão, do HUD, das janelas e da barra. A vista é flipped: a origem fica no topo.

NSFont* FalaFont(CGFloat size, CGFloat cssWeight, BOOL serif, BOOL tabular);
// SF Pro e SF Mono com o peso do CSS no eixo wght, como a referência pede.
NSFont* FalaSans(CGFloat size, CGFloat cssWeight);
NSFont* FalaMono(CGFloat size, CGFloat cssWeight);
CGFloat FalaTextY(NSFont* font, CGFloat boxY, CGFloat lineHeight);
CGSize FalaMeasure(NSString* text, NSFont* font, CGFloat tracking);
CGFloat FalaWidth(NSString* text, NSFont* font, CGFloat tracking);
// Devolve o texto inteiro se ele couber na largura. Senão corta e termina com reticências.
NSString* FalaFit(NSString* text, NSFont* font, CGFloat width, CGFloat tracking);
void FalaDrawText(NSString* text, CGFloat x, CGFloat boxY, NSFont* font, NSColor* color, CGFloat lineHeight,
                  CGFloat tracking);
// Texto posto como o CSS põe: a caixa da linha começa em lineTop e tem lineHeight de altura.
void FalaText(NSString* text, CGFloat x, CGFloat lineTop, CGFloat lineHeight, NSFont* font, NSColor* color,
              CGFloat tracking);
// Topo da caixa de linha de b que alinha a linha de base de b com a de a (align-items: baseline).
CGFloat FalaBaselineTop(NSFont* a, CGFloat aTop, CGFloat aLine, NSFont* b, CGFloat bLine);
void FalaDrawCentered(NSString* text, NSRect box, NSFont* font, NSColor* color, CGFloat tracking);
NSString* FalaKeyName(uint64_t key);
// A tecla na forma curta da interface: ⌥ direita, ⌥ esquerda, ou o nome.
NSString* FalaKeyShort(uint64_t key);
// O símbolo da tecla na dica do cartão: ⌥ para as duas Option.
NSString* FalaKeyGlyph(uint64_t key);
NSArray<NSString*>* FalaWrap(NSString* text, NSFont* font, CGFloat width, CGFloat tracking);
NSArray<NSString*>* FalaBalance(NSString* text, NSFont* font, CGFloat width, CGFloat tracking);
void FalaPrepare(CGContextRef context);
// Arredonda as bordas da caixa ao ponto inteiro, como o Chrome arredonda as caixas do CSS na referência
// (o meio ponto sobe). Vale para caixa cuja posição vem de largura de texto ou de centralização.
NSRect FalaSnap(NSRect rect);

// O teste visual liga o registro de textos e ícones. Fora dele, desenhar não grava nada.
void FalaTextLogBegin(void);
NSString* FalaTextLogJSON(void);
void FalaTextLogEnd(void);

NSBezierPath* FalaBottomRound(NSRect rect, CGFloat radius);
NSBezierPath* FalaRound(NSRect rect, CGFloat radius);
void FalaFill(NSBezierPath* path, NSColor* color);
void FalaFillRect(NSRect rect, NSColor* color);
void FalaStroke(NSBezierPath* path, NSColor* color, CGFloat width);

// Os dois ombros côncavos que fundem o cartão ao notch, um de cada lado do corpo.
NSBezierPath* FalaShoulders(CGFloat bodyX, CGFloat bodyWidth, CGFloat size);
void FalaTrafficLights(CGFloat x, CGFloat y);

// Tecla escura do cartão, do HUD e do painel. Devolve a largura.
CGFloat FalaCardKeyWidth(NSString* text, CGFloat padding);
void FalaCardKey(NSString* text, CGFloat x, CGFloat y, CGFloat padding, NSColor* ground, NSColor* ink);

// A marca do Fala!: três barras e um ponto de exclamação, centrados na caixa. Com logName, cada peça entra
// no inventário do teste visual como ícone, com esse nome.
void FalaMark(NSRect box, CGFloat bar, CGFloat gap, CGFloat margin, CGFloat exclGap, const CGFloat heights[5], NSColor* bars,
              NSColor* excl, const char* logName = nullptr);

// Ícones em traço. A caixa tem o tamanho do svg da referência; viewBox é o lado do desenho.
void FalaIconCheck(NSRect box, NSColor* ink, CGFloat stroke);
void FalaIconTray(NSRect box, NSColor* ink, CGFloat stroke);
void FalaIconCross(NSRect box, NSColor* ink, CGFloat stroke);
void FalaIconLock(NSRect box, NSColor* ink, CGFloat stroke);
void FalaIconCopy(NSRect box, NSColor* ink, CGFloat stroke);
void FalaIconTrash(NSRect box, NSColor* ink, CGFloat stroke);
void FalaIconMic(NSRect box, NSColor* ink, CGFloat stroke);
void FalaIconPerson(NSRect box, NSColor* ink, CGFloat stroke);
void FalaIconBang(NSRect box, NSColor* ink, CGFloat stroke);
// A seta dupla: para cima sobe o cartão ou o HUD, para baixo traz o cartão de volta. viewBox de 12.
void FalaIconFold(NSRect box, NSColor* ink, CGFloat stroke, BOOL up);
// A seta para o lado da linha Modelo, em viewBox 10: M3.5 2 6.5 5 3.5 8.
void FalaIconChevron(NSRect box, NSColor* ink, CGFloat stroke);
