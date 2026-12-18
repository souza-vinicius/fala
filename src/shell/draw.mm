#import "shell/draw.h"
#import "shell/tokens.h"

#import <Carbon/Carbon.h>

#include <algorithm>
#include <cmath>
#include <string>
#include <vector>

namespace {

struct TextoDesenhado {
  std::string texto;
  double x = 0;
  double y = 0;
  double largura = 0;
  double altura = 0;
  double tamanho = 0;
  int peso = 400;
  int vermelho = 0;
  int verde = 0;
  int azul = 0;
  int alfa = 255;
};

bool registroLigado = false;
std::vector<TextoDesenhado> registro;

int canal8(CGFloat valor) {
  return std::clamp(static_cast<int>(std::lround(valor * 255.0)), 0, 255);
}

int pesoDaFonte(NSFont* font) {
  NSFontDescriptor* descriptor = font.fontDescriptor;
  NSDictionary* variacao = [descriptor objectForKey:NSFontVariationAttribute];
  NSNumber* peso = variacao[@(0x77676874)];
  if (peso != nil) {
    return static_cast<int>(std::lround(peso.doubleValue));
  }
  return 400;
}

std::string jsonString(const std::string& texto) {
  std::string saida;
  saida.reserve(texto.size() + 2);
  saida.push_back('"');
  for (unsigned char byte : texto) {
    if (byte == '"' || byte == '\\') {
      saida.push_back('\\');
      saida.push_back(static_cast<char>(byte));
    } else if (byte < 0x20) {
      saida.push_back(' ');
    } else {
      saida.push_back(static_cast<char>(byte));
    }
  }
  saida.push_back('"');
  return saida;
}

void anotarTexto(NSString* text, CGFloat x, CGFloat boxY, NSFont* font, NSColor* color, CGFloat lineHeight,
                 CGFloat tracking) {
  if (!registroLigado || text.length == 0 || font == nil) {
    return;
  }
  NSColor* srgb = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: color;
  TextoDesenhado item;
  item.texto = text.UTF8String ?: "";
  item.x = x;
  item.y = boxY;
  item.largura = FalaMeasure(text, font, tracking).width;
  item.altura = lineHeight > 0 ? lineHeight : font.pointSize;
  item.tamanho = font.pointSize;
  item.peso = pesoDaFonte(font);
  item.vermelho = canal8(srgb.redComponent);
  item.verde = canal8(srgb.greenComponent);
  item.azul = canal8(srgb.blueComponent);
  item.alfa = canal8(srgb.alphaComponent);
  registro.push_back(std::move(item));
}

}  // namespace

void FalaTextLogBegin(void) {
  registroLigado = true;
  registro.clear();
}

void FalaTextLogEnd(void) {
  registroLigado = false;
  registro.clear();
}

bool mesmoTexto(const TextoDesenhado& a, const TextoDesenhado& b) {
  return a.texto == b.texto && a.x == b.x && a.y == b.y && a.largura == b.largura && a.altura == b.altura &&
         a.tamanho == b.tamanho && a.peso == b.peso && a.vermelho == b.vermelho && a.verde == b.verde &&
         a.azul == b.azul && a.alfa == b.alfa;
}

// O cacheDisplayInRect do AppKit chama drawRect duas vezes com o mesmo resultado.
std::size_t textosUnicos() {
  while (registro.size() % 2 == 0 && !registro.empty()) {
    const std::size_t metade = registro.size() / 2;
    bool repetido = true;
    for (std::size_t indice = 0; indice < metade; ++indice) {
      if (!mesmoTexto(registro[indice], registro[indice + metade])) {
        repetido = false;
        break;
      }
    }
    if (!repetido) {
      break;
    }
    registro.resize(metade);
  }
  return registro.size();
}

NSString* FalaTextLogJSON(void) {
  const std::size_t total = textosUnicos();
  std::string json = "{\"textos\":[";
  for (std::size_t indice = 0; indice < total; ++indice) {
    const TextoDesenhado& item = registro[indice];
    if (indice != 0) {
      json += ',';
    }
    char numeros[160];
    std::snprintf(numeros, sizeof(numeros),
                  ",\"x\":%.2f,\"y\":%.2f,\"largura\":%.2f,\"altura\":%.2f,\"tamanho\":%.2f,\"peso\":%d,"
                  "\"cor\":[%d,%d,%d,%d]}",
                  item.x, item.y, item.largura, item.altura, item.tamanho, item.peso, item.vermelho, item.verde,
                  item.azul, item.alfa);
    json += "{\"texto\":";
    json += jsonString(item.texto);
    json += numeros;
  }
  json += "]}";
  return [NSString stringWithUTF8String:json.c_str()] ?: @"{\"textos\":[]}";
}

NSFont* FalaFont(CGFloat size, CGFloat cssWeight, BOOL serif, BOOL tabular) {
  // O peso do CSS é o eixo wght. systemFontOfSize:weight: cai num peso nomeado (650 vira Bold).
  NSFont* font = [NSFont systemFontOfSize:size];
  if (serif) {
    NSFontDescriptor* designed = [font.fontDescriptor fontDescriptorWithDesign:NSFontDescriptorSystemDesignSerif];
    if (designed != nil) {
      NSFont* next = [NSFont fontWithDescriptor:designed size:size];
      if (next != nil) {
        font = next;
      }
    }
  }
  NSFontDescriptor* varied = [font.fontDescriptor fontDescriptorByAddingAttributes:@{
    NSFontVariationAttribute : @{@(0x77676874) : @(cssWeight)},
  }];
  NSFont* exact = [NSFont fontWithDescriptor:varied size:size];
  if (exact != nil) {
    font = exact;
  }
  if (tabular) {
    NSFontDescriptor* described = [font.fontDescriptor fontDescriptorByAddingAttributes:@{
      NSFontFeatureSettingsAttribute : @[
        @{
          NSFontFeatureTypeIdentifierKey : @(kNumberSpacingType),
          NSFontFeatureSelectorIdentifierKey : @(kMonospacedNumbersSelector),
        }
      ]
    }];
    NSFont* next = [NSFont fontWithDescriptor:described size:size];
    if (next != nil) {
      font = next;
    }
  }
  return font;
}

CGFloat FalaTextY(NSFont* font, CGFloat boxY, CGFloat lineHeight) {
  const CGFloat natural = font.ascender - font.descender + font.leading;
  if (lineHeight <= 0) {
    lineHeight = natural;
  }
  CGFloat lead = (lineHeight - natural) / 2.0;
  if (lead > 0.5) {
    lead -= 0.7;
  }
  if (lead < 0) {
    lead = 0;
  }
  return boxY + lead;
}

static NSDictionary* textAttributes(NSFont* font, NSColor* color, CGFloat tracking) {
  NSMutableDictionary* attributes = [@{
    NSFontAttributeName : font,
    NSForegroundColorAttributeName : color ?: NSColor.whiteColor,
  } mutableCopy];
  if (tracking != 0) {
    attributes[NSKernAttributeName] = @(tracking);
  }
  return attributes;
}

CGSize FalaMeasure(NSString* text, NSFont* font, CGFloat tracking) {
  if (text.length == 0 || font == nil) {
    return NSZeroSize;
  }
  return [text sizeWithAttributes:textAttributes(font, NSColor.blackColor, tracking)];
}

NSString* FalaFit(NSString* text, NSFont* font, CGFloat width, CGFloat tracking) {
  if (text.length == 0 || font == nil || FalaMeasure(text, font, tracking).width <= width) {
    return text;
  }
  NSMutableArray<NSString*>* pieces = [NSMutableArray array];
  [text enumerateSubstringsInRange:NSMakeRange(0, text.length)
                           options:NSStringEnumerationByComposedCharacterSequences
                        usingBlock:^(NSString* piece, NSRange, NSRange, BOOL*) {
                          [pieces addObject:piece];
                        }];
  NSString* (^cut)(NSUInteger) = ^NSString*(NSUInteger count) {
    NSString* head = [[pieces subarrayWithRange:NSMakeRange(0, count)] componentsJoinedByString:@""];
    head = [head stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    return [head stringByAppendingString:@"\u2026"];
  };
  NSUInteger low = 0;
  NSUInteger high = pieces.count;
  while (low < high) {
    const NSUInteger mid = (low + high + 1) / 2;
    if (FalaMeasure(cut(mid), font, tracking).width <= width) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  return cut(low);
}

void FalaDrawText(NSString* text, CGFloat x, CGFloat boxY, NSFont* font, NSColor* color, CGFloat lineHeight,
                  CGFloat tracking) {
  if (text.length == 0 || font == nil) {
    return;
  }
  const CGFloat y = FalaTextY(font, boxY, lineHeight);
  anotarTexto(text, x, boxY, font, color, lineHeight, tracking);
  [text drawAtPoint:NSMakePoint(x, y) withAttributes:textAttributes(font, color, tracking)];
}

void FalaDrawCentered(NSString* text, NSRect box, NSFont* font, NSColor* color, CGFloat tracking) {
  if (text.length == 0 || font == nil) {
    return;
  }
  const CGSize size = FalaMeasure(text, font, tracking);
  const CGFloat natural = font.ascender - font.descender + font.leading;
  const CGFloat x = NSMidX(box) - size.width / 2.0;
  const CGFloat boxY = NSMinY(box) + (NSHeight(box) - natural) / 2.0;
  FalaDrawText(text, x, boxY, font, color, natural, tracking);
}

NSString* FalaKeyName(uint64_t key) {
  if (key == kVK_RightOption) {
    return @"Option direita";
  }
  if (key == kVK_Option) {
    return @"Option esquerda";
  }
  if (key == kVK_Escape) {
    return @"Esc";
  }
  return [NSString stringWithFormat:@"tecla %llu", static_cast<unsigned long long>(key)];
}

NSArray<NSString*>* FalaWrap(NSString* text, NSFont* font, CGFloat width, CGFloat tracking) {
  if (text.length == 0) {
    return @[];
  }
  NSArray<NSString*>* words = [text componentsSeparatedByString:@" "];
  NSMutableArray<NSString*>* lines = [NSMutableArray array];
  NSMutableString* current = [NSMutableString string];
  for (NSString* word in words) {
    if (word.length == 0) {
      continue;
    }
    NSString* trial = current.length == 0 ? word : [current stringByAppendingFormat:@" %@", word];
    if (current.length > 0 && FalaMeasure(trial, font, tracking).width > width) {
      [lines addObject:[current copy]];
      [current setString:word];
    } else {
      [current setString:trial];
    }
  }
  if (current.length > 0) {
    [lines addObject:[current copy]];
  }
  return lines;
}

NSArray<NSString*>* FalaBalance(NSString* text, NSFont* font, CGFloat width, CGFloat tracking) {
  NSArray<NSString*>* full = FalaWrap(text, font, width, tracking);
  if (full.count <= 1) {
    return full;
  }
  CGFloat narrow = 0;
  for (NSString* word in [text componentsSeparatedByString:@" "]) {
    narrow = std::max(narrow, FalaMeasure(word, font, tracking).width);
  }
  CGFloat wide = width;
  if (narrow >= wide) {
    return full;
  }
  for (int step = 0; step < 18; ++step) {
    const CGFloat mid = (narrow + wide) / 2.0;
    if (FalaWrap(text, font, mid, tracking).count > full.count) {
      narrow = mid;
    } else {
      wide = mid;
    }
  }
  return FalaWrap(text, font, wide, tracking);
}

void FalaPrepare(CGContextRef context) {
  CGContextSetShouldSmoothFonts(context, false);
  CGContextSetAllowsFontSmoothing(context, false);
  CGContextSetShouldAntialias(context, true);
  CGContextSetAllowsAntialiasing(context, true);
}

NSBezierPath* FalaBottomRound(NSRect rect, CGFloat radius) {
  const CGFloat r = std::min(radius, std::min(rect.size.width, rect.size.height) / 2);
  const CGFloat x = NSMinX(rect);
  const CGFloat y = NSMinY(rect);
  const CGFloat w = NSWidth(rect);
  const CGFloat h = NSHeight(rect);
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path moveToPoint:NSMakePoint(x, y)];
  [path lineToPoint:NSMakePoint(x + w, y)];
  [path lineToPoint:NSMakePoint(x + w, y + h - r)];
  [path appendBezierPathWithArcFromPoint:NSMakePoint(x + w, y + h)
                                 toPoint:NSMakePoint(x + w - r, y + h)
                                  radius:r];
  [path lineToPoint:NSMakePoint(x + r, y + h)];
  [path appendBezierPathWithArcFromPoint:NSMakePoint(x, y + h) toPoint:NSMakePoint(x, y + h - r) radius:r];
  [path closePath];
  return path;
}

NSBezierPath* FalaRound(NSRect rect, CGFloat radius) {
  return [NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius];
}

void FalaFill(NSBezierPath* path, NSColor* color) {
  [color setFill];
  [path fill];
}

void FalaFillRect(NSRect rect, NSColor* color) {
  [color setFill];
  NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
}

void FalaStroke(NSBezierPath* path, NSColor* color, CGFloat width) {
  [color setStroke];
  path.lineWidth = width;
  path.lineCapStyle = NSLineCapStyleRound;
  path.lineJoinStyle = NSLineJoinStyleRound;
  [path stroke];
}

static NSColor* need(unsigned hex) {
  return [NSColor colorWithSRGBRed:((hex >> 16) & 255) / 255.0
                             green:((hex >> 8) & 255) / 255.0
                              blue:(hex & 255) / 255.0
                             alpha:1];
}

NSRect FalaDrawChrome(NSRect bounds, NSString* side) {
  NSBezierPath* shape = FalaRound(bounds, fala_ui::kWindowRadius);
  [NSGraphicsContext.currentContext saveGraphicsState];
  [shape addClip];
  FalaFill(shape, fala_ui::Paper());
  [fala_ui::Titlebar() setFill];
  NSRectFill(NSMakeRect(0, 1, NSWidth(bounds), 36));
  FalaFillRect(NSMakeRect(0, 37, NSWidth(bounds), 1), fala_ui::TitlebarLine());
  FalaTraffic(13, 14);
  NSFont* titleFont = FalaFont(13, 400, YES, NO);
  NSString* title = @"Fala!";
  const CGSize titleSize = FalaMeasure(title, titleFont, 0.13);
  FalaDrawText(title, NSMidX(bounds) - titleSize.width / 2.0, 11, titleFont, fala_ui::Hex(0x4A4337), 17, 0.13);
  if (side.length > 0) {
    NSFont* sideFont = FalaFont(9, 400, NO, NO);
    const CGFloat tracking = 0.9;
    const CGSize sideSize = FalaMeasure(side, sideFont, tracking);
    FalaDrawText(side, NSMaxX(bounds) - 13 - sideSize.width, 13.5, sideFont, fala_ui::SideInk(), 11, tracking);
  }
  [NSGraphicsContext.currentContext restoreGraphicsState];
  FalaStroke(FalaRound(NSInsetRect(bounds, 0.5, 0.5), fala_ui::kWindowRadius - 0.5), fala_ui::WindowBorder(), 1);
  return NSMakeRect(13, 14, 11, 11);
}

void FalaTraffic(CGFloat x, CGFloat y) {
  const unsigned colors[] = {0xDF665C, 0xD9A441, 0x7FAB6C};
  for (int index = 0; index < 3; ++index) {
    NSRect dot = NSMakeRect(x + index * 19, y, 11, 11);
    FalaFill(FalaRound(dot, 5.5), need(colors[index]));
  }
}

static NSBezierPath* scaled(NSBezierPath* path, NSRect box, CGFloat viewBox, CGFloat icon) {
  const CGFloat scale = icon / viewBox;
  const CGFloat ox = NSMidX(box) - icon / 2.0;
  const CGFloat oy = NSMidY(box) - icon / 2.0;
  NSAffineTransform* transform = [NSAffineTransform transform];
  [transform translateXBy:ox yBy:oy];
  [transform scaleBy:scale];
  [path transformUsingAffineTransform:transform];
  return path;
}

void FalaCheck(NSRect box) {
  [[NSColor colorWithSRGBRed:0xED / 255.0 green:0x6A / 255.0 blue:0x43 / 255.0 alpha:0.16] setFill];
  [[NSBezierPath bezierPathWithOvalInRect:box] fill];
  NSBezierPath* mark = [NSBezierPath bezierPath];
  [mark moveToPoint:NSMakePoint(2.2, 6.4)];
  [mark lineToPoint:NSMakePoint(4.7, 8.9)];
  [mark lineToPoint:NSMakePoint(9.8, 3.5)];
  FalaStroke(scaled(mark, box, 12, 10), need(0xF07A52), 1.8 * (10.0 / 12.0));
}

void FalaLock(NSRect box) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path appendBezierPathWithRoundedRect:NSMakeRect(3.4, 7, 9.2, 6.4) xRadius:1.7 yRadius:1.7];
  [path moveToPoint:NSMakePoint(5.4, 7)];
  [path lineToPoint:NSMakePoint(5.4, 5.2)];
  [path appendBezierPathWithArcWithCenter:NSMakePoint(8, 5.2)
                                   radius:2.6
                               startAngle:180
                                 endAngle:0
                                clockwise:NO];
  [path lineToPoint:NSMakePoint(10.6, 7)];
  NSColor* ink = [NSColor colorWithSRGBRed:0xF3 / 255.0 green:0xEE / 255.0 blue:0xE4 / 255.0 alpha:0.66];
  FalaStroke(scaled(path, box, 16, 10), ink, 1.35 * (10.0 / 16.0));
}

void FalaCopyIcon(NSRect box) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path appendBezierPathWithRoundedRect:NSMakeRect(5.4, 5.4, 8, 8) xRadius:1.6 yRadius:1.6];
  [path moveToPoint:NSMakePoint(10.6, 5.4)];
  [path lineToPoint:NSMakePoint(10.6, 3.9)];
  [path appendBezierPathWithArcFromPoint:NSMakePoint(9.1, 2.4) toPoint:NSMakePoint(7.6, 2.4) radius:1.5];
  [path lineToPoint:NSMakePoint(3.9, 2.4)];
  [path appendBezierPathWithArcFromPoint:NSMakePoint(2.4, 2.4) toPoint:NSMakePoint(2.4, 3.9) radius:1.5];
  [path lineToPoint:NSMakePoint(2.4, 9.1)];
  [path appendBezierPathWithArcFromPoint:NSMakePoint(2.4, 10.6) toPoint:NSMakePoint(3.9, 10.6) radius:1.5];
  [path lineToPoint:NSMakePoint(5.4, 10.6)];
  FalaStroke(scaled(path, box, 16, 13), need(0x8B8172), 1.4 * (13.0 / 16.0));
}

void FalaTrashIcon(NSRect box) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path moveToPoint:NSMakePoint(3.6, 4.7)];
  [path lineToPoint:NSMakePoint(12.4, 4.7)];
  [path moveToPoint:NSMakePoint(6.4, 4.7)];
  [path lineToPoint:NSMakePoint(6.4, 3.5)];
  [path appendBezierPathWithArcFromPoint:NSMakePoint(6.4, 2.5) toPoint:NSMakePoint(7.4, 2.5) radius:1];
  [path lineToPoint:NSMakePoint(8.6, 2.5)];
  [path appendBezierPathWithArcFromPoint:NSMakePoint(9.6, 2.5) toPoint:NSMakePoint(9.6, 3.5) radius:1];
  [path lineToPoint:NSMakePoint(9.6, 4.7)];
  [path moveToPoint:NSMakePoint(5, 4.7)];
  [path lineToPoint:NSMakePoint(5.45, 12)];
  [path lineToPoint:NSMakePoint(6.65, 13.1)];
  [path lineToPoint:NSMakePoint(9.35, 13.1)];
  [path lineToPoint:NSMakePoint(10.55, 12)];
  [path lineToPoint:NSMakePoint(11, 4.7)];
  [path moveToPoint:NSMakePoint(6.8, 7)];
  [path lineToPoint:NSMakePoint(6.8, 10.7)];
  [path moveToPoint:NSMakePoint(9.2, 7)];
  [path lineToPoint:NSMakePoint(9.2, 10.7)];
  FalaStroke(scaled(path, box, 16, 13), need(0x8B8172), 1.4 * (13.0 / 16.0));
}

void FalaMicIcon(NSRect box) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path appendBezierPathWithRoundedRect:NSMakeRect(5.7, 2.4, 4.6, 7.2) xRadius:2.3 yRadius:2.3];
  [path moveToPoint:NSMakePoint(3.7, 7.7)];
  [path curveToPoint:NSMakePoint(12.3, 7.7) controlPoint1:NSMakePoint(3.7, 11.2) controlPoint2:NSMakePoint(12.3, 11.2)];
  [path moveToPoint:NSMakePoint(8, 12)];
  [path lineToPoint:NSMakePoint(8, 13.8)];
  [path moveToPoint:NSMakePoint(5.9, 13.8)];
  [path lineToPoint:NSMakePoint(10.1, 13.8)];
  FalaStroke(scaled(path, box, 16, 16), need(0x5E5547), 1.5);
}

void FalaAccessIcon(NSRect box) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path appendBezierPathWithOvalInRect:NSMakeRect(6.2, 2.4, 3.6, 3.6)];
  [path moveToPoint:NSMakePoint(8, 6.4)];
  [path lineToPoint:NSMakePoint(8, 10.4)];
  [path moveToPoint:NSMakePoint(5.4, 8.2)];
  [path lineToPoint:NSMakePoint(10.6, 8.2)];
  [path moveToPoint:NSMakePoint(8, 10.4)];
  [path lineToPoint:NSMakePoint(5.7, 13.4)];
  [path moveToPoint:NSMakePoint(8, 10.4)];
  [path lineToPoint:NSMakePoint(10.3, 13.4)];
  FalaStroke(scaled(path, box, 16, 16), need(0x5E5547), 1.5);
}

void FalaKeyboardIcon(NSRect box) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path appendBezierPathWithRoundedRect:NSMakeRect(2.2, 4.2, 11.6, 7.6) xRadius:1.6 yRadius:1.6];
  const CGFloat keys[] = {4.7, 7.1, 9.5, 11.4};
  for (CGFloat key : keys) {
    [path moveToPoint:NSMakePoint(key, 7)];
    [path lineToPoint:NSMakePoint(key + 0.1, 7)];
  }
  [path moveToPoint:NSMakePoint(5.7, 9.6)];
  [path lineToPoint:NSMakePoint(10.3, 9.6)];
  FalaStroke(scaled(path, box, 16, 16), need(0x5E5547), 1.4);
}

void FalaDownloadIcon(NSRect box) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path moveToPoint:NSMakePoint(8, 3.2)];
  [path lineToPoint:NSMakePoint(8, 11.2)];
  [path moveToPoint:NSMakePoint(4.6, 8)];
  [path lineToPoint:NSMakePoint(8, 11.6)];
  [path lineToPoint:NSMakePoint(11.4, 8)];
  FalaStroke(scaled(path, box, 16, 16), need(0x5E5547), 1.5);
}
