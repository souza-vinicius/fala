#include "tests/visual_estados.h"

#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>

#include <algorithm>
#include <clocale>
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

int diferentesNaFaixa(const Image& proto, const Image& app, int y0, int y1, int dx, int dy) {
  int ruins = 0;
  for (int y = y0; y < y1; ++y) {
    const int yy = y + dy;
    for (int x = 0; x < proto.width; ++x) {
      const int xx = x + dx;
      if (yy < 0 || yy >= app.height || xx < 0 || xx >= app.width || !perto(pixelEm(proto, x, y), pixelEm(app, xx, yy))) {
        ++ruins;
      }
    }
  }
  return ruins;
}

void piorFaixa(const Image& proto, const Image& app, int* y0out, int* y1out, int* difout, int* dxout, int* dyout,
               int* melhorout) {
  int melhorY = 0;
  int melhorDif = -1;
  const int altura = 24;
  for (int y0 = 0; y0 < proto.height; y0 += altura) {
    const int y1 = std::min(proto.height, y0 + altura);
    const int dif = diferentesNaFaixa(proto, app, y0, y1, 0, 0);
    if (dif > melhorDif) {
      melhorDif = dif;
      melhorY = y0;
    }
  }
  const int y0 = melhorY;
  const int y1 = std::min(proto.height, y0 + altura);
  int bx = 0;
  int by = 0;
  int bm = melhorDif;
  for (int dy = -3; dy <= 3; ++dy) {
    for (int dx = -3; dx <= 3; ++dx) {
      const int dif = diferentesNaFaixa(proto, app, y0, y1, dx, dy);
      if (dif < bm) {
        bm = dif;
        bx = dx;
        by = dy;
      }
    }
  }
  *y0out = y0;
  *y1out = y1;
  *difout = melhorDif;
  *dxout = bx;
  *dyout = by;
  *melhorout = bm;
}

void escreveDeslocamento(char* texto, int dx, int dy) {
  auto parte = [](char* destino, int valor) {
    if (valor > 0) {
      std::snprintf(destino, 8, "+%d", valor);
    } else {
      std::snprintf(destino, 8, "%d", valor);
    }
  };
  char a[8];
  char b[8];
  parte(a, dx);
  parte(b, dy);
  std::snprintf(texto, 24, "(%s,%s)", a, b);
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

}  // namespace

int main() {
  std::setlocale(LC_NUMERIC, "C");
  int failed = 0;
  for (int index = 0; index < kEstadoCount; ++index) {
    const std::string nome = kEstados[index];
    const std::string protoPath = std::string("tests/visual/prototipo/") + nome + ".png";
    const std::string appPath = std::string("build/visual/app/") + nome + ".png";
    const Image proto = loadPng(protoPath);
    const Image app = loadPng(appPath);
    if (proto.width == 0 || app.width == 0) {
      std::printf("%-32s sem imagem\n", nome.c_str());
      failed = 1;
      continue;
    }
    if (proto.width != app.width || proto.height != app.height) {
      std::printf("%-32s tamanho %dx%d contra %dx%d\n", nome.c_str(), app.width, app.height, proto.width,
                  proto.height);
      failed = 1;
      continue;
    }
    const int count = proto.width * proto.height;
    const std::vector<uint32_t> sementes = fundosDa(proto);
    int iguais = 0;
    int conteudo = 0;
    int conteudoIgual = 0;
    std::vector<uint8_t> diff(static_cast<std::size_t>(count) * 4, 255);
    for (int pixel = 0; pixel < count; ++pixel) {
      const uint8_t* a = proto.pixels.data() + static_cast<std::size_t>(pixel) * 4;
      const uint8_t* b = app.pixels.data() + static_cast<std::size_t>(pixel) * 4;
      const int delta = std::max(canal(a[0], b[0]), std::max(canal(a[1], b[1]), canal(a[2], b[2])));
      const bool igual = delta <= 16;
      if (igual) {
        ++iguais;
      }
      const bool chao = fundo(a, sementes) && fundo(b, sementes);
      if (!chao) {
        ++conteudo;
        if (igual) {
          ++conteudoIgual;
        }
      }
      uint8_t* out = diff.data() + static_cast<std::size_t>(pixel) * 4;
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
    const double geral = static_cast<double>(iguais) / static_cast<double>(count);
    const double sem = conteudo == 0 ? 1 : static_cast<double>(conteudoIgual) / static_cast<double>(conteudo);
    int faixa0 = 0;
    int faixa1 = 0;
    int faixaDif = 0;
    int faixaDx = 0;
    int faixaDy = 0;
    int faixaMelhor = 0;
    piorFaixa(proto, app, &faixa0, &faixa1, &faixaDif, &faixaDx, &faixaDy, &faixaMelhor);
    char deslocamento[24];
    escreveDeslocamento(deslocamento, faixaDx, faixaDy);
    std::printf("%-32s %dx%d  geral %.4f  sem-fundo %.4f  pior faixa %d-%d dif %d, melhor %s %d\n", nome.c_str(),
                proto.width, proto.height, geral, sem, faixa0, faixa1, faixaDif, deslocamento, faixaMelhor);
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
    if (geral < 0.98) {
      failed = 1;
    }
  }
  return failed;
}
