#include "tests/visual_estados.h"

#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>

#include <algorithm>
#include <clocale>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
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
  image.pixels.resize(raw.size());
  const int stride = image.width * 4;
  for (int y = 0; y < image.height; ++y) {
    std::memcpy(image.pixels.data() + static_cast<std::size_t>(y) * stride,
                raw.data() + static_cast<std::size_t>(image.height - 1 - y) * stride, stride);
  }
  return image;
}

bool fundo(const uint8_t* pixel) {
  return pixel[0] <= 2 && pixel[1] <= 2 && pixel[2] <= 2;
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
    int iguais = 0;
    int conteudo = 0;
    int conteudoIgual = 0;
    std::vector<uint8_t> diff(static_cast<std::size_t>(count) * 4, 255);
    for (int pixel = 0; pixel < count; ++pixel) {
      const uint8_t* a = proto.pixels.data() + static_cast<std::size_t>(pixel) * 4;
      const uint8_t* b = app.pixels.data() + static_cast<std::size_t>(pixel) * 4;
      const int delta = std::max(std::abs(a[0] - b[0]), std::max(std::abs(a[1] - b[1]), std::abs(a[2] - b[2])));
      const bool perto = delta <= 16;
      if (perto) {
        ++iguais;
      }
      const bool chao = fundo(a) && fundo(b);
      if (!chao) {
        ++conteudo;
        if (perto) {
          ++conteudoIgual;
        }
      }
      uint8_t* out = diff.data() + static_cast<std::size_t>(pixel) * 4;
      if (perto) {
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
    std::printf("%-32s %dx%d  geral %.4f  sem-fundo %.4f\n", nome.c_str(), proto.width, proto.height, geral, sem);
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
