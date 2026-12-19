#include "tests/visual_estados.h"

#import <Foundation/Foundation.h>

#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>

#include <algorithm>
#include <clocale>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

namespace {

struct Image {
  int width = 0;
  int height = 0;
  std::vector<uint8_t> pixels;
};

Image loadPng(const std::string& path) {
  Image image;
  CFStringRef text = CFStringCreateWithCString(kCFAllocatorDefault, path.c_str(), kCFStringEncodingUTF8);
  if (text == nullptr) {
    return image;
  }
  CFURLRef url = CFURLCreateWithFileSystemPath(kCFAllocatorDefault, text, kCFURLPOSIXPathStyle, false);
  CFRelease(text);
  if (url == nullptr) {
    return image;
  }
  CGImageSourceRef source = CGImageSourceCreateWithURL(url, nullptr);
  CFRelease(url);
  if (source == nullptr) {
    return image;
  }
  CGImageRef picture = CGImageSourceCreateImageAtIndex(source, 0, nullptr);
  CFRelease(source);
  if (picture == nullptr) {
    return image;
  }
  image.width = static_cast<int>(CGImageGetWidth(picture));
  image.height = static_cast<int>(CGImageGetHeight(picture));
  std::vector<uint8_t> raw(static_cast<std::size_t>(image.width) * static_cast<std::size_t>(image.height) * 4);
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  const auto info = static_cast<CGBitmapInfo>(static_cast<uint32_t>(kCGImageAlphaPremultipliedLast) |
                                              static_cast<uint32_t>(kCGBitmapByteOrder32Big));
  CGContextRef context = CGBitmapContextCreate(raw.data(), image.width, image.height, 8, image.width * 4, space, info);
  CGColorSpaceRelease(space);
  if (context != nullptr) {
    CGContextDrawImage(context, CGRectMake(0, 0, image.width, image.height), picture);
    CGContextRelease(context);
  }
  CGImageRelease(picture);
  // A linha 0 do CGBitmapContext já é o topo. Inverter aqui punha o lado a lado de cabeça para baixo.
  image.pixels = std::move(raw);
  return image;
}

int canal(int a, int b) { return std::abs(a - b); }

bool pertoDe(const uint8_t* pixel, uint32_t cor) {
  return std::max(canal(pixel[0], (cor >> 16) & 255),
                  std::max(canal(pixel[1], (cor >> 8) & 255), canal(pixel[2], cor & 255))) <= 16;
}

bool perto(const uint8_t* a, const uint8_t* b) {
  return std::max(canal(a[0], b[0]), std::max(canal(a[1], b[1]), canal(a[2], b[2]))) <= 16;
}

// Cores da referência que cobrem mais de 3% dos pixels, com folga de 16 por canal.
std::vector<uint32_t> fundosDa(const Image& image) {
  const int total = image.width * image.height;
  std::unordered_map<uint32_t, int> hist;
  hist.reserve(static_cast<std::size_t>(total / 16));
  for (int i = 0; i < total; ++i) {
    const uint8_t* p = image.pixels.data() + static_cast<std::size_t>(i) * 4;
    const uint32_t cor = (static_cast<uint32_t>(p[0]) << 16) | (static_cast<uint32_t>(p[1]) << 8) | p[2];
    hist[cor] += 1;
  }
  std::vector<std::pair<int, uint32_t>> ordem;
  ordem.reserve(hist.size());
  for (const auto& item : hist) {
    ordem.push_back({item.second, item.first});
  }
  std::sort(ordem.begin(), ordem.end(), [](const auto& a, const auto& b) { return a.first > b.first; });

  std::vector<uint32_t> sementes;
  std::vector<char> tomado(static_cast<std::size_t>(total), 0);
  const double minimo = total * 0.03;
  for (const auto& item : ordem) {
    if (item.first <= total * 0.005) {
      break;
    }
    bool ja = false;
    for (uint32_t semente : sementes) {
      const uint8_t amostra[3] = {static_cast<uint8_t>((item.second >> 16) & 255),
                                  static_cast<uint8_t>((item.second >> 8) & 255),
                                  static_cast<uint8_t>(item.second & 255)};
      if (pertoDe(amostra, semente)) {
        ja = true;
        break;
      }
    }
    if (ja) {
      continue;
    }
    int cobre = 0;
    for (int i = 0; i < total; ++i) {
      if (tomado[static_cast<std::size_t>(i)]) {
        continue;
      }
      if (pertoDe(image.pixels.data() + static_cast<std::size_t>(i) * 4, item.second)) {
        ++cobre;
      }
    }
    if (cobre <= minimo) {
      continue;
    }
    sementes.push_back(item.second);
    for (int i = 0; i < total; ++i) {
      if (!tomado[static_cast<std::size_t>(i)] &&
          pertoDe(image.pixels.data() + static_cast<std::size_t>(i) * 4, item.second)) {
        tomado[static_cast<std::size_t>(i)] = 1;
      }
    }
  }
  return sementes;
}

bool fundo(const uint8_t* pixel, const std::vector<uint32_t>& sementes) {
  for (uint32_t semente : sementes) {
    if (pertoDe(pixel, semente)) {
      return true;
    }
  }
  return false;
}

const uint8_t* pixelEm(const Image& image, int x, int y) {
  return image.pixels.data() + (static_cast<std::size_t>(y) * image.width + x) * 4;
}

bool savePng(const std::string& path, int width, int height, const std::vector<uint8_t>& pixels) {
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGDataProviderRef provider = CGDataProviderCreateWithData(nullptr, pixels.data(), pixels.size(), nullptr);
  const auto info = static_cast<CGBitmapInfo>(static_cast<uint32_t>(kCGImageAlphaPremultipliedLast) |
                                              static_cast<uint32_t>(kCGBitmapByteOrder32Big));
  CGImageRef image = CGImageCreate(width, height, 8, 32, width * 4, space, info, provider, nullptr, false,
                                   kCGRenderingIntentDefault);
  CGDataProviderRelease(provider);
  CGColorSpaceRelease(space);
  if (image == nullptr) {
    return false;
  }
  CFStringRef text = CFStringCreateWithCString(kCFAllocatorDefault, path.c_str(), kCFStringEncodingUTF8);
  CFURLRef url = CFURLCreateWithFileSystemPath(kCFAllocatorDefault, text, kCFURLPOSIXPathStyle, false);
  CFRelease(text);
  CGImageDestinationRef dest = CGImageDestinationCreateWithURL(url, CFSTR("public.png"), 1, nullptr);
  CFRelease(url);
  if (dest == nullptr) {
    CGImageRelease(image);
    return false;
  }
  CGImageDestinationAddImage(dest, image, nullptr);
  const bool ok = CGImageDestinationFinalize(dest);
  CFRelease(dest);
  CGImageRelease(image);
  return ok;
}

void paint(std::vector<uint8_t>& canvas, int canvasW, int originX, int originY, const Image& image) {
  for (int y = 0; y < image.height; ++y) {
    for (int x = 0; x < image.width; ++x) {
      const uint8_t* src = image.pixels.data() + (static_cast<std::size_t>(y) * image.width + x) * 4;
      uint8_t* dst = canvas.data() + (static_cast<std::size_t>(originY + y) * canvasW + (originX + x)) * 4;
      dst[0] = src[0];
      dst[1] = src[1];
      dst[2] = src[2];
      dst[3] = 255;
    }
  }
}

struct Texto {
  std::string texto;
  double x = 0;
  double y = 0;
  double largura = 0;
  double altura = 0;
  double tamanho = 0;
  int peso = 0;
  int cor[4] = {0, 0, 0, 255};
  bool usado = false;
};

int canalCor(int valor) { return std::clamp(valor, 0, 255); }

// chave "textos" lê o texto; chave "icones" lê os ícones em traço, com o nome no lugar do texto.
std::vector<Texto> lerInventario(const std::string& path, NSString* chave = @"textos") {
  std::vector<Texto> textos;
  NSString* arquivo = [NSString stringWithUTF8String:path.c_str()];
  NSData* dados = [NSData dataWithContentsOfFile:arquivo];
  if (dados == nil) {
    return textos;
  }
  id json = [NSJSONSerialization JSONObjectWithData:dados options:0 error:nil];
  NSArray* lista = [json isKindOfClass:[NSDictionary class]] ? json[chave] : nil;
  if (![lista isKindOfClass:[NSArray class]]) {
    return textos;
  }
  for (NSDictionary* item in lista) {
    if (![item isKindOfClass:[NSDictionary class]]) {
      continue;
    }
    Texto texto;
    id rotulo = [chave isEqualToString:@"icones"] ? item[@"nome"] : item[@"texto"];
    texto.texto = [rotulo isKindOfClass:[NSString class]] ? [rotulo UTF8String] : "";
    texto.x = [item[@"x"] doubleValue];
    texto.y = [item[@"y"] doubleValue];
    texto.largura = [item[@"largura"] doubleValue];
    texto.altura = [item[@"altura"] doubleValue];
    texto.tamanho = [item[@"tamanho"] doubleValue];
    texto.peso = [item[@"peso"] intValue];
    NSArray* cor = item[@"cor"];
    if ([cor isKindOfClass:[NSArray class]]) {
      for (NSUInteger canal = 0; canal < cor.count && canal < 4; ++canal) {
        texto.cor[canal] = canalCor([cor[canal] intValue]);
      }
      if (cor.count < 4) {
        texto.cor[3] = 255;
      }
    }
    textos.push_back(std::move(texto));
  }
  return textos;
}

bool textoCompativel(const Texto& proto, const Texto& app) {
  if (proto.texto != app.texto) {
    return false;
  }
  if (std::abs(proto.x - app.x) > 2.0 || std::abs(proto.y - app.y) > 2.0) {
    return false;
  }
  if (std::abs(proto.tamanho - app.tamanho) > 0.5) {
    return false;
  }
  if (proto.peso != app.peso) {
    return false;
  }
  for (int canal = 0; canal < 4; ++canal) {
    if (std::abs(proto.cor[canal] - app.cor[canal]) > 16) {
      return false;
    }
  }
  return true;
}

// O ícone confere nome, caixa e cor. O traço fica fora dos pixels: o Chrome e o CoreGraphics suavizam a borda
// da curva de jeitos diferentes, mesmo com o desenho no mesmo lugar.
bool iconeCompativel(const Texto& proto, const Texto& app) {
  if (proto.texto != app.texto) {
    return false;
  }
  if (std::abs(proto.x - app.x) > 1.0 || std::abs(proto.y - app.y) > 1.0) {
    return false;
  }
  if (std::abs(proto.largura - app.largura) > 0.5 || std::abs(proto.altura - app.altura) > 0.5) {
    return false;
  }
  for (int canal = 0; canal < 4; ++canal) {
    if (std::abs(proto.cor[canal] - app.cor[canal]) > 16) {
      return false;
    }
  }
  return true;
}

void imprimirIcone(const char* tipo, const Texto& icone) {
  std::printf("  %s ícone %s em (%.2f, %.2f) %.1fx%.1f cor %d,%d,%d,%d\n", tipo, icone.texto.c_str(), icone.x, icone.y,
              icone.largura, icone.altura, icone.cor[0], icone.cor[1], icone.cor[2], icone.cor[3]);
}

void imprimirTexto(const char* tipo, const Texto& texto) {
  std::printf("  %s \"%s\" em (%.2f, %.2f) tamanho %.2f peso %d\n", tipo, texto.texto.c_str(), texto.x, texto.y,
              texto.tamanho, texto.peso);
}

struct InventarioConta {
  int iguais = 0;
  int total = 0;
  int faltas = 0;
  int sobras = 0;
  int iconesIguais = 0;
  int iconesTotal = 0;
};

InventarioConta conferirLista(std::vector<Texto> proto, std::vector<Texto> app, bool icones) {
  InventarioConta conta;
  conta.total = static_cast<int>(proto.size());
  int iguais = 0;
  int faltas = 0;
  int sobras = 0;
  for (auto& item : proto) {
    int melhor = -1;
    double distancia = 1e9;
    for (int indice = 0; indice < static_cast<int>(app.size()); ++indice) {
      const Texto& candidato = app[static_cast<std::size_t>(indice)];
      if (candidato.usado || !(icones ? iconeCompativel(item, candidato) : textoCompativel(item, candidato))) {
        continue;
      }
      const double dx = item.x - app[static_cast<std::size_t>(indice)].x;
      const double dy = item.y - app[static_cast<std::size_t>(indice)].y;
      const double atual = dx * dx + dy * dy;
      if (atual < distancia) {
        distancia = atual;
        melhor = indice;
      }
    }
    if (melhor < 0) {
      if (icones) {
        imprimirIcone("falta", item);
      } else {
        imprimirTexto("falta", item);
      }
      ++faltas;
      continue;
    }
    app[static_cast<std::size_t>(melhor)].usado = true;
    ++iguais;
  }
  for (const auto& item : app) {
    if (!item.usado) {
      if (icones) {
        imprimirIcone("sobra", item);
      } else {
        imprimirTexto("sobra", item);
      }
      ++sobras;
    }
  }
  conta.iguais = iguais;
  conta.faltas = faltas;
  conta.sobras = sobras;
  return conta;
}

InventarioConta conferirInventario(const std::string& nome) {
  const std::string protoJson = std::string("build/visual/referencia/") + nome + ".json";
  const std::string appJson = std::string("build/visual/app/") + nome + ".json";
  InventarioConta conta = conferirLista(lerInventario(protoJson), lerInventario(appJson), false);
  const InventarioConta icones = conferirLista(lerInventario(protoJson, @"icones"), lerInventario(appJson, @"icones"), true);
  conta.faltas += icones.faltas;
  conta.sobras += icones.sobras;
  conta.iconesIguais = icones.iguais;
  conta.iconesTotal = icones.total;
  return conta;
}

// A captura e o bitmap do app são 2×. O inventário está em pontos.
constexpr int kEscala = 2;
constexpr int kFolgaTexto = 2;
constexpr int kFolgaPixels = 12;

struct Caixa {
  int x0 = 0;
  int y0 = 0;
  int x1 = 0;
  int y1 = 0;
};

void acrescentarCaixas(std::vector<Caixa>& caixas, const std::vector<Texto>& textos, int largura, int altura) {
  for (const auto& texto : textos) {
    if (texto.largura <= 0 || texto.altura <= 0) {
      continue;
    }
    const int x0 = static_cast<int>(std::floor(texto.x * kEscala)) - kFolgaTexto;
    const int y0 = static_cast<int>(std::floor(texto.y * kEscala)) - kFolgaTexto;
    const int x1 = static_cast<int>(std::ceil((texto.x + texto.largura) * kEscala)) + kFolgaTexto;
    const int y1 = static_cast<int>(std::ceil((texto.y + texto.altura) * kEscala)) + kFolgaTexto;
    caixas.push_back(Caixa{std::max(0, x0), std::max(0, y0), std::min(largura, x1), std::min(altura, y1)});
  }
}

std::vector<char> mascaraDeTexto(int largura, int altura, const std::vector<Texto>& proto, const std::vector<Texto>& app) {
  std::vector<Caixa> caixas;
  acrescentarCaixas(caixas, proto, largura, altura);
  acrescentarCaixas(caixas, app, largura, altura);
  std::vector<char> mascara(static_cast<std::size_t>(largura) * static_cast<std::size_t>(altura), 0);
  for (const auto& caixa : caixas) {
    for (int y = caixa.y0; y < caixa.y1; ++y) {
      char* linha = mascara.data() + static_cast<std::size_t>(y) * largura;
      for (int x = caixa.x0; x < caixa.x1; ++x) {
        linha[x] = 1;
      }
    }
  }
  return mascara;
}

bool pertoVizinhanca(const Image& imagem, int x, int y, const uint8_t* pixel) {
  for (int dy = -1; dy <= 1; ++dy) {
    for (int dx = -1; dx <= 1; ++dx) {
      const int xx = x + dx;
      const int yy = y + dy;
      if (xx < 0 || yy < 0 || xx >= imagem.width || yy >= imagem.height) {
        continue;
      }
      if (perto(pixel, pixelEm(imagem, xx, yy))) {
        return true;
      }
    }
  }
  return false;
}

}  // namespace

int main() {
  std::setlocale(LC_NUMERIC, "C");
  int failed = 0;
  for (int index = 0; index < kEstadoCount; ++index) {
    const std::string nome = kEstados[index];
    const std::string protoPath = std::string("build/visual/referencia/") + nome + ".png";
    const std::string appPath = std::string("build/visual/app/") + nome + ".png";
    const InventarioConta inventario = conferirInventario(nome);
    if (inventario.faltas != 0 || inventario.sobras != 0) {
      failed = 1;
    }
    const Image proto = loadPng(protoPath);
    const Image app = loadPng(appPath);
    if (proto.width == 0 || app.width == 0) {
      std::printf("%-32s sem imagem  inventario %d/%d icones %d/%d faltas %d sobras %d\n", nome.c_str(),
                  inventario.iguais, inventario.total, inventario.iconesIguais, inventario.iconesTotal, inventario.faltas,
                  inventario.sobras);
      failed = 1;
      continue;
    }
    if (proto.width != app.width || proto.height != app.height) {
      std::printf("%-32s tamanho %dx%d contra %dx%d  inventario %d/%d icones %d/%d faltas %d sobras %d\n", nome.c_str(),
                  app.width, app.height, proto.width, proto.height, inventario.iguais, inventario.total,
                  inventario.iconesIguais, inventario.iconesTotal, inventario.faltas, inventario.sobras);
      failed = 1;
      continue;
    }
    const int count = proto.width * proto.height;
    const std::vector<uint32_t> sementesProto = fundosDa(proto);
    const std::vector<uint32_t> sementesApp = fundosDa(app);
    // A máscara cobre as caixas de texto e de ícone da referência e do app.
    auto protoTextos = lerInventario(std::string("build/visual/referencia/") + nome + ".json");
    auto appTextos = lerInventario(std::string("build/visual/app/") + nome + ".json");
    for (auto& icone : lerInventario(std::string("build/visual/referencia/") + nome + ".json", @"icones")) {
      protoTextos.push_back(std::move(icone));
    }
    for (auto& icone : lerInventario(std::string("build/visual/app/") + nome + ".json", @"icones")) {
      appTextos.push_back(std::move(icone));
    }
    const std::vector<char> mascara = mascaraDeTexto(proto.width, proto.height, protoTextos, appTextos);
    int iguais = 0;
    int conteudo = 0;
    int conteudoIgual = 0;
    int resto = 0;
    int restoIgual = 0;
    std::vector<uint8_t> diff(static_cast<std::size_t>(count) * 4, 255);
    for (int y = 0; y < proto.height; ++y) {
      for (int x = 0; x < proto.width; ++x) {
        const uint8_t* a = pixelEm(proto, x, y);
        const uint8_t* b = pixelEm(app, x, y);
        const int delta = std::max(canal(a[0], b[0]), std::max(canal(a[1], b[1]), canal(a[2], b[2])));
        const bool igual = pertoVizinhanca(app, x, y, a) || pertoVizinhanca(proto, x, y, b);
        if (igual) {
          ++iguais;
        }
        const bool chao = fundo(a, sementesProto) && fundo(b, sementesApp);
        if (!chao) {
          ++conteudo;
          if (igual) {
            ++conteudoIgual;
          }
          if (!mascara[static_cast<std::size_t>(y) * proto.width + x]) {
            ++resto;
            if (igual) {
              ++restoIgual;
            }
          }
        }
        uint8_t* out = diff.data() + (static_cast<std::size_t>(y) * proto.width + x) * 4;
        if (igual) {
          out[0] = 18;
          out[1] = 18;
          out[2] = 18;
        } else {
          const int mag = std::min(255, delta * 4);
          out[0] = static_cast<uint8_t>(mag);
          out[1] = 0;
          out[2] = 0;
        }
        out[3] = 255;
      }
    }
    const double geral = static_cast<double>(iguais) / static_cast<double>(count);
    const double semMascara = conteudo == 0 ? 1 : static_cast<double>(conteudoIgual) / static_cast<double>(conteudo);
    const double comMascara = resto == 0 ? 1 : static_cast<double>(restoIgual) / static_cast<double>(resto);
    std::printf("%-32s %dx%d  inventario %d/%d icones %d/%d faltas %d sobras %d  mascara %.4f (%d px)  sem mascara %.4f  "
                "geral %.4f\n",
                nome.c_str(), proto.width, proto.height, inventario.iguais, inventario.total, inventario.iconesIguais,
                inventario.iconesTotal, inventario.faltas, inventario.sobras, comMascara, resto - restoIgual, semMascara,
                geral);
    const int canvasW = proto.width * 3;
    std::vector<uint8_t> canvas(static_cast<std::size_t>(canvasW) * proto.height * 4, 0);
    for (std::size_t byte = 3; byte < canvas.size(); byte += 4) {
      canvas[byte] = 255;
    }
    paint(canvas, canvasW, 0, 0, proto);
    paint(canvas, canvasW, proto.width, 0, app);
    Image diffImage;
    diffImage.width = proto.width;
    diffImage.height = proto.height;
    diffImage.pixels = std::move(diff);
    paint(canvas, canvasW, proto.width * 2, 0, diffImage);
    const std::string side = std::string("build/visual/lado-a-lado/") + nome + ".png";
    if (!savePng(side, canvasW, proto.height, canvas)) {
      std::fprintf(stderr, "não gravei %s\n", side.c_str());
      failed = 1;
    }
    // Num estado com pouco desenho, poucos pixels de quina decidiam a nota: o Chrome e o CoreGraphics enchem
    // a curva de jeitos diferentes. O estado falha com mais de 2% do desenho diferente e mais de 12 pixels.
    const int diferentes = resto - restoIgual;
    if (comMascara < 0.98 && diferentes > kFolgaPixels) {
      failed = 1;
    }
  }
  return failed;
}
