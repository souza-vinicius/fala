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

// Um ícone em traço como o inventário o lê: o nome do desenho, a caixa do svg e a cor do traço.
struct IconeDesenhado {
  std::string nome;
  double x = 0;
  double y = 0;
  double largura = 0;
  double altura = 0;
  int vermelho = 0;
  int verde = 0;
  int azul = 0;
  int alfa = 255;
};

bool registroLigado = false;
std::vector<TextoDesenhado> registro;
std::vector<IconeDesenhado> icones;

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

void anotarIcone(const char* nome, NSRect box, NSColor* color) {
  if (!registroLigado) {
    return;
  }
  NSColor* srgb = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: color;
  IconeDesenhado item;
  item.nome = nome;
  item.x = NSMinX(box);
  item.y = NSMinY(box);
  item.largura = NSWidth(box);
  item.altura = NSHeight(box);
  item.vermelho = canal8(srgb.redComponent);
  item.verde = canal8(srgb.greenComponent);
  item.azul = canal8(srgb.blueComponent);
  item.alfa = canal8(srgb.alphaComponent);
  icones.push_back(std::move(item));
}

}  // namespace

void FalaTextLogBegin(void) {
  registroLigado = true;
  registro.clear();
  icones.clear();
}

void FalaTextLogEnd(void) {
  registroLigado = false;
  registro.clear();
  icones.clear();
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

bool mesmoIcone(const IconeDesenhado& a, const IconeDesenhado& b) {
  return a.nome == b.nome && a.x == b.x && a.y == b.y && a.largura == b.largura && a.altura == b.altura &&
         a.vermelho == b.vermelho && a.verde == b.verde && a.azul == b.azul && a.alfa == b.alfa;
}

// Os ícones repetem como os textos quando o AppKit desenha duas vezes.
std::size_t iconesUnicos() {
  while (icones.size() % 2 == 0 && !icones.empty()) {
    const std::size_t metade = icones.size() / 2;
    bool repetido = true;
    for (std::size_t indice = 0; indice < metade; ++indice) {
      if (!mesmoIcone(icones[indice], icones[indice + metade])) {
        repetido = false;
        break;
      }
    }
    if (!repetido) {
      break;
    }
    icones.resize(metade);
  }
  return icones.size();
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
  json += "],\"icones\":[";
  const std::size_t totalIcones = iconesUnicos();
  for (std::size_t indice = 0; indice < totalIcones; ++indice) {
    const IconeDesenhado& item = icones[indice];
    if (indice != 0) {
      json += ',';
    }
    char numeros[160];
    std::snprintf(numeros, sizeof(numeros),
                  ",\"x\":%.2f,\"y\":%.2f,\"largura\":%.2f,\"altura\":%.2f,\"cor\":[%d,%d,%d,%d]}", item.x, item.y,
                  item.largura, item.altura, item.vermelho, item.verde, item.azul, item.alfa);
    json += "{\"nome\":";
    json += jsonString(item.nome);
    json += numeros;
  }
  json += "]}";
  return [NSString stringWithUTF8String:json.c_str()] ?: @"{\"textos\":[],\"icones\":[]}";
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
  // O padrão do NSBezierPath achata a curva em cordas de até 0,6. Num raio de 1 a 2 pt a corda corta a ponta
  // da barra e a quina do botão. Com 0,1 a curva fica como a do Chrome na referência.
  [NSBezierPath setDefaultFlatness:0.1];
  CGContextSetFlatness(context, 0.1);
}

NSRect FalaSnap(NSRect rect) {
  // A folga de 1e-6 segura a conta que dá 21,4999999 onde o desenho pediu 21,5.
  const auto ponto = [](CGFloat valor) { return std::floor(valor + 0.5 + 1e-6); };
  const CGFloat x0 = ponto(NSMinX(rect));
  const CGFloat y0 = ponto(NSMinY(rect));
  const CGFloat x1 = ponto(NSMaxX(rect));
  const CGFloat y1 = ponto(NSMaxY(rect));
  return NSMakeRect(x0, y0, x1 - x0, y1 - y0);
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

NSFont* FalaSans(CGFloat size, CGFloat cssWeight) { return FalaFont(size, cssWeight, NO, NO); }

NSFont* FalaMono(CGFloat size, CGFloat cssWeight) {
  // SF Mono, como o ui-monospace da referência. O peso vai no eixo wght para o inventário ler.
  NSFont* font = [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
  NSFontDescriptor* varied = [font.fontDescriptor fontDescriptorByAddingAttributes:@{
    NSFontVariationAttribute : @{@(0x77676874) : @(cssWeight)},
  }];
  NSFont* exact = [NSFont fontWithDescriptor:varied size:size];
  return exact != nil ? exact : font;
}

CGFloat FalaWidth(NSString* text, NSFont* font, CGFloat tracking) { return FalaMeasure(text, font, tracking).width; }

void FalaText(NSString* text, CGFloat x, CGFloat lineTop, CGFloat lineHeight, NSFont* font, NSColor* color,
              CGFloat tracking) {
  if (text.length == 0 || font == nil) {
    return;
  }
  const CGFloat natural = font.ascender - font.descender + font.leading;
  FalaDrawText(text, x, lineTop + (lineHeight - natural) / 2.0, font, color, natural, tracking);
}

CGFloat FalaBaselineTop(NSFont* a, CGFloat aTop, CGFloat aLine, NSFont* b, CGFloat bLine) {
  const CGFloat naturalA = a.ascender - a.descender + a.leading;
  const CGFloat naturalB = b.ascender - b.descender + b.leading;
  const CGFloat baseline = aTop + (aLine - naturalA) / 2.0 + a.ascender;
  return baseline - ((bLine - naturalB) / 2.0 + b.ascender);
}

NSString* FalaKeyShort(uint64_t key) {
  if (key == kVK_RightOption || key == 0) {
    return @"⌥ direita";
  }
  if (key == kVK_Option) {
    return @"⌥ esquerda";
  }
  return FalaKeyName(key);
}

NSString* FalaKeyGlyph(uint64_t key) {
  if (key == kVK_RightOption || key == kVK_Option || key == 0) {
    return @"⌥";
  }
  return FalaKeyName(key);
}

NSBezierPath* FalaShoulders(CGFloat bodyX, CGFloat bodyWidth, CGFloat size) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  const CGFloat left = bodyX - size;
  [path moveToPoint:NSMakePoint(left, 0)];
  [path lineToPoint:NSMakePoint(bodyX, 0)];
  [path lineToPoint:NSMakePoint(bodyX, size)];
  [path appendBezierPathWithArcWithCenter:NSMakePoint(left, size) radius:size startAngle:0 endAngle:270 clockwise:YES];
  [path closePath];
  const CGFloat right = bodyX + bodyWidth;
  [path moveToPoint:NSMakePoint(right + size, 0)];
  [path lineToPoint:NSMakePoint(right, 0)];
  [path lineToPoint:NSMakePoint(right, size)];
  [path appendBezierPathWithArcWithCenter:NSMakePoint(right + size, size)
                                   radius:size
                               startAngle:180
                                 endAngle:270
                                clockwise:NO];
  [path closePath];
  return path;
}

void FalaTrafficLights(CGFloat x, CGFloat y) {
  NSColor* colors[] = {fala_ui::TrafficRed(), fala_ui::TrafficYellow(), fala_ui::TrafficGreen()};
  for (int index = 0; index < 3; ++index) {
    [colors[index] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + index * 20, y, 12, 12)] fill];
  }
}

CGFloat FalaCardKeyWidth(NSString* text, CGFloat padding) {
  return std::max<CGFloat>(20, FalaWidth(text, FalaMono(11, 500), 0) + 2 * padding);
}

void FalaCardKey(NSString* text, CGFloat x, CGFloat y, CGFloat padding, NSColor* ground, NSColor* ink) {
  NSFont* font = FalaMono(11, 500);
  const CGFloat width = FalaCardKeyWidth(text, padding);
  FalaFill(FalaRound(FalaSnap(NSMakeRect(x, y, width, 20)), 5), ground);
  const CGFloat textW = FalaWidth(text, font, 0);
  FalaText(text, x + (width - textW) / 2.0, y + 4.5, 11, font, ink, 0);
}

void FalaMark(NSRect box, CGFloat bar, CGFloat gap, CGFloat margin, CGFloat exclGap, const CGFloat heights[5],
              NSColor* bars, NSColor* excl, const char* logName) {
  const auto piece = [&](NSRect rect, NSColor* color) {
    const NSRect snapped = FalaSnap(rect);
    FalaFill(FalaRound(snapped, bar / 2.0), color);
    if (logName != nullptr) {
      anotarIcone(logName, snapped, color);
    }
  };
  const CGFloat width = 3 * bar + 3 * gap + margin + bar;
  const CGFloat center = NSMidY(box);
  CGFloat x = NSMinX(box) + (NSWidth(box) - width) / 2.0;
  for (int index = 0; index < 3; ++index) {
    const CGFloat height = heights[index];
    piece(NSMakeRect(x, center - height / 2.0, bar, height), bars);
    x += bar + gap;
  }
  x += margin;
  const CGFloat column = heights[3] + exclGap + heights[4];
  const CGFloat top = center - column / 2.0;
  piece(NSMakeRect(x, top, bar, heights[3]), excl);
  piece(NSMakeRect(x, top + heights[3] + exclGap, bar, heights[4]), excl);
}

namespace {

void strokeIcon(const char* nome, NSBezierPath* path, NSRect box, CGFloat viewBox, NSColor* ink, CGFloat stroke,
                NSLineCapStyle cap, NSLineJoinStyle join) {
  anotarIcone(nome, box, ink);
  const CGFloat scale = NSWidth(box) / viewBox;
  NSAffineTransform* transform = [NSAffineTransform transform];
  [transform translateXBy:NSMinX(box) yBy:NSMinY(box)];
  [transform scaleBy:scale];
  [path transformUsingAffineTransform:transform];
  path.lineWidth = stroke * scale;
  path.lineCapStyle = cap;
  path.lineJoinStyle = join;
  [ink setStroke];
  [path stroke];
}

}  // namespace

void FalaIconCheck(NSRect box, NSColor* ink, CGFloat stroke) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path moveToPoint:NSMakePoint(2, 5.2)];
  [path lineToPoint:NSMakePoint(4.1, 7.2)];
  [path lineToPoint:NSMakePoint(8, 3)];
  strokeIcon("check", path, box, 10, ink, stroke, NSLineCapStyleRound, NSLineJoinStyleRound);
}

void FalaIconTray(NSRect box, NSColor* ink, CGFloat stroke) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path moveToPoint:NSMakePoint(2.5, 10.5)];
  [path lineToPoint:NSMakePoint(6, 10.5)];
  [path lineToPoint:NSMakePoint(7, 12.5)];
  [path lineToPoint:NSMakePoint(11, 12.5)];
  [path lineToPoint:NSMakePoint(12, 10.5)];
  [path lineToPoint:NSMakePoint(15.5, 10.5)];
  [path moveToPoint:NSMakePoint(4.2, 4.5)];
  [path lineToPoint:NSMakePoint(13.8, 4.5)];
  [path lineToPoint:NSMakePoint(15.5, 10.5)];
  [path lineToPoint:NSMakePoint(15.5, 14)];
  [path appendBezierPathWithArcWithCenter:NSMakePoint(14.5, 14) radius:1 startAngle:0 endAngle:90 clockwise:NO];
  [path lineToPoint:NSMakePoint(2.5, 15)];
  [path appendBezierPathWithArcWithCenter:NSMakePoint(2.5, 14) radius:1 startAngle:90 endAngle:180 clockwise:NO];
  [path lineToPoint:NSMakePoint(1.5, 10.5)];
  [path closePath];
  strokeIcon("bandeja", path, box, 18, ink, stroke, NSLineCapStyleRound, NSLineJoinStyleRound);
}

void FalaIconCross(NSRect box, NSColor* ink, CGFloat stroke) {
  NSBezierPath* path = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(2, 2, 14, 14)];
  [path moveToPoint:NSMakePoint(6.5, 6.5)];
  [path lineToPoint:NSMakePoint(11.5, 11.5)];
  [path moveToPoint:NSMakePoint(11.5, 6.5)];
  [path lineToPoint:NSMakePoint(6.5, 11.5)];
  strokeIcon("xis", path, box, 18, ink, stroke, NSLineCapStyleRound, NSLineJoinStyleMiter);
}

void FalaIconLock(NSRect box, NSColor* ink, CGFloat stroke) {
  NSBezierPath* path = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(3.5, 8, 11, 7.5) xRadius:2 yRadius:2];
  [path moveToPoint:NSMakePoint(6, 8)];
  [path lineToPoint:NSMakePoint(6, 6)];
  [path appendBezierPathWithArcWithCenter:NSMakePoint(9, 6) radius:3 startAngle:180 endAngle:360 clockwise:NO];
  [path lineToPoint:NSMakePoint(12, 8)];
  strokeIcon("cadeado", path, box, 18, ink, stroke, NSLineCapStyleRound, NSLineJoinStyleRound);
}

void FalaIconCopy(NSRect box, NSColor* ink, CGFloat stroke) {
  NSBezierPath* path = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(5.5, 5.5, 8, 8) xRadius:1.8 yRadius:1.8];
  [path moveToPoint:NSMakePoint(10.5, 3.2)];
  [path lineToPoint:NSMakePoint(10.5, 3)];
  [path appendBezierPathWithArcWithCenter:NSMakePoint(9, 3) radius:1.5 startAngle:0 endAngle:270 clockwise:YES];
  [path lineToPoint:NSMakePoint(4, 1.5)];
  [path appendBezierPathWithArcWithCenter:NSMakePoint(4, 3) radius:1.5 startAngle:270 endAngle:180 clockwise:YES];
  [path lineToPoint:NSMakePoint(2.5, 8)];
  [path appendBezierPathWithArcWithCenter:NSMakePoint(4, 8) radius:1.5 startAngle:180 endAngle:90 clockwise:YES];
  [path lineToPoint:NSMakePoint(4.3, 9.5)];
  strokeIcon("copiar", path, box, 16, ink, stroke, NSLineCapStyleButt, NSLineJoinStyleRound);
}

void FalaIconTrash(NSRect box, NSColor* ink, CGFloat stroke) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path moveToPoint:NSMakePoint(2.5, 4.5)];
  [path lineToPoint:NSMakePoint(13.5, 4.5)];
  [path moveToPoint:NSMakePoint(6.5, 4.5)];
  [path lineToPoint:NSMakePoint(6.5, 3)];
  [path lineToPoint:NSMakePoint(9.5, 3)];
  [path lineToPoint:NSMakePoint(9.5, 4.5)];
  [path moveToPoint:NSMakePoint(4, 4.5)];
  [path appendBezierPathWithArcFromPoint:NSMakePoint(4.768, 13.5) toPoint:NSMakePoint(10.3, 13.5) radius:1];
  [path appendBezierPathWithArcFromPoint:NSMakePoint(11.232, 13.5) toPoint:NSMakePoint(12, 4.5) radius:1];
  [path lineToPoint:NSMakePoint(12, 4.5)];
  strokeIcon("lixo", path, box, 16, ink, stroke, NSLineCapStyleRound, NSLineJoinStyleRound);
}

void FalaIconMic(NSRect box, NSColor* ink, CGFloat stroke) {
  NSBezierPath* path = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(6.5, 2.5, 5, 8.5) xRadius:2.5 yRadius:2.5];
  [path moveToPoint:NSMakePoint(4, 8.8)];
  [path appendBezierPathWithArcWithCenter:NSMakePoint(9, 8.8) radius:5 startAngle:180 endAngle:0 clockwise:YES];
  [path moveToPoint:NSMakePoint(9, 13.8)];
  [path lineToPoint:NSMakePoint(9, 15.7)];
  strokeIcon("microfone", path, box, 18, ink, stroke, NSLineCapStyleRound, NSLineJoinStyleMiter);
}

void FalaIconPerson(NSRect box, NSColor* ink, CGFloat stroke) {
  NSBezierPath* path = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(7.6, 2.2, 2.8, 2.8)];
  [path moveToPoint:NSMakePoint(3.5, 6.5)];
  [path lineToPoint:NSMakePoint(9, 7.6)];
  [path lineToPoint:NSMakePoint(14.5, 6.5)];
  [path moveToPoint:NSMakePoint(9, 7.6)];
  [path lineToPoint:NSMakePoint(9, 11)];
  [path lineToPoint:NSMakePoint(6.6, 15.5)];
  [path moveToPoint:NSMakePoint(9, 11)];
  [path lineToPoint:NSMakePoint(11.4, 15.5)];
  strokeIcon("pessoa", path, box, 18, ink, stroke, NSLineCapStyleRound, NSLineJoinStyleRound);
}

void FalaIconBang(NSRect box, NSColor* ink, CGFloat stroke) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path moveToPoint:NSMakePoint(11, 5.5)];
  [path lineToPoint:NSMakePoint(11, 13)];
  [path moveToPoint:NSMakePoint(11, 16.6)];
  [path lineToPoint:NSMakePoint(11, 16.7)];
  strokeIcon("exclamacao", path, box, 22, ink, stroke, NSLineCapStyleRound, NSLineJoinStyleMiter);
}

void FalaIconFold(NSRect box, NSColor* ink, CGFloat stroke, BOOL up) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  const CGFloat tops[2] = {up ? 6.5 : 2.0, up ? 10.0 : 5.5};
  for (const CGFloat y : tops) {
    const CGFloat tip = up ? y - 3 : y + 3;
    [path moveToPoint:NSMakePoint(3, y)];
    [path lineToPoint:NSMakePoint(6, tip)];
    [path lineToPoint:NSMakePoint(9, y)];
  }
  strokeIcon(up ? "subir" : "descer", path, box, 12, ink, stroke, NSLineCapStyleRound, NSLineJoinStyleRound);
}

void FalaIconChevron(NSRect box, NSColor* ink, CGFloat stroke) {
  NSBezierPath* path = [NSBezierPath bezierPath];
  [path moveToPoint:NSMakePoint(3.5, 2)];
  [path lineToPoint:NSMakePoint(6.5, 5)];
  [path lineToPoint:NSMakePoint(3.5, 8)];
  strokeIcon("avancar", path, box, 10, ink, stroke, NSLineCapStyleRound, NSLineJoinStyleRound);
}
