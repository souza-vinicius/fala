#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

#include "fala/ports.hpp"
#include "fala/types.hpp"
#include "shell/card_view.h"
#include "shell/tray_window.h"
#include "tests/visual_estados.h"

#include <chrono>
#include <cstdio>
#include <string>
#include <vector>

namespace {

fala::Clip clip(std::uint64_t ident, const char* text) {
  auto plain = fala::accept_plain(text);
  if (!plain) {
    std::fprintf(stderr, "texto recusado: %s\n", text);
    std::exit(1);
  }
  return fala::Clip{ident, *plain, {}};
}

fala::Picture cardPicture(const std::string& nome) {
  fala::Picture picture;
  if (nome == "ocioso") {
    picture.card = fala::CardIdle{fala::NoticeNone{}};
    return picture;
  }
  if (nome == "senha") {
    picture.card = fala::CardIdle{fala::NoticePassword{}};
    return picture;
  }
  if (nome == "ouvindo") {
    picture.card = fala::CardListening{fala::RemainingHidden{}, 0};
    return picture;
  }
  if (nome == "ouvindo com o tempo que falta") {
    picture.card = fala::CardListening{fala::RemainingLeft{std::chrono::seconds(5)}, 25.0 / 30.0};
    return picture;
  }
  if (nome == "escrevendo") {
    picture.card = fala::CardWriting{};
    return picture;
  }
  if (nome == "entregue") {
    auto taken = clip(1, "Chego em dez minutos.");
    picture.card = fala::CardIdle{fala::NoticeDelivered{taken.id}};
    picture.front.push_back(taken);
    return picture;
  }
  if (nome == "guardada") {
    auto taken = clip(2, "Pode deixar o relatório para amanhã de manhã.");
    picture.card = fala::CardIdle{fala::NoticeHeld{taken.id}};
    picture.front.push_back(taken);
    return picture;
  }
  if (nome == "descartada esc") {
    picture.card = fala::CardIdle{fala::NoticeDiscarded{fala::DiscardWhy::cancelled}};
    return picture;
  }
  if (nome == "descartada áudio vazio") {
    picture.card = fala::CardIdle{fala::NoticeDiscarded{fala::DiscardWhy::empty_audio}};
    return picture;
  }
  if (nome == "descartada falha do modelo") {
    picture.card = fala::CardIdle{fala::NoticeDiscarded{fala::DiscardWhy::model_failed}};
    return picture;
  }
  if (nome == "recortes no cartão") {
    picture.card = fala::CardIdle{fala::NoticeNone{}};
    picture.front.push_back(clip(1, "Chego em dez minutos."));
    picture.front.push_back(clip(2, "Pode deixar o relatório para amanhã de manhã."));
    picture.front.push_back(clip(3, "Padaria perto do escritório"));
    picture.tray_count = 4;
    picture.listen.insert(fala::Key{kVK_RightOption});
    return picture;
  }
  if (nome == "download em curso") {
    picture.gate = fala::GateFetching{0.62};
    return picture;
  }
  if (nome == "download falhou") {
    picture.gate = fala::GateFetchFailed{};
    return picture;
  }
  if (nome == "permissões") {
    picture.gate = fala::GateBlocked{
        {fala::Blocker::microphone, fala::Blocker::accessibility, fala::Blocker::input_monitoring}};
    return picture;
  }
  if (nome == "permissões e download") {
    picture.gate = fala::GateBlocked{{fala::Blocker::input_monitoring, fala::Blocker::model}};
    return picture;
  }
  std::fprintf(stderr, "estado sem cartão: %s\n", nome.c_str());
  std::exit(1);
}

fala::TrayView trayFor(const std::string& nome) {
  fala::TrayView tray;
  tray.shortcut = fala::Key{kVK_RightOption};
  if (nome == "bandeja vazia") {
    return tray;
  }
  const auto prazo = std::chrono::duration_cast<fala::Duration>(std::chrono::hours(24));
  tray.rows.push_back({clip(1, "Chego em dez minutos."), prazo});
  tray.rows.push_back({clip(2, "Pode deixar o relatório para amanhã de manhã."), prazo - std::chrono::minutes(2)});
  tray.rows.push_back({clip(3, "Padaria perto do escritório"), prazo - std::chrono::minutes(63)});
  tray.rows.push_back(
      {clip(4, "Oi, segue o texto que comentei na reunião."), prazo - std::chrono::minutes(300)});
  return tray;
}

bool gateState(const std::string& nome) {
  return nome == "download em curso" || nome == "download falhou" || nome == "permissões" ||
         nome == "permissões e download";
}

bool trayState(const std::string& nome) { return nome == "bandeja com recortes" || nome == "bandeja vazia"; }

BOOL saveView(NSView* view, NSSize size, NSString* path) {
  view.frame = NSMakeRect(0, 0, size.width, size.height);
  NSWindow* window = [[NSWindow alloc] initWithContentRect:NSMakeRect(-8000, -8000, size.width, size.height)
                                                  styleMask:NSWindowStyleMaskBorderless
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
  window.opaque = NO;
  window.backgroundColor = NSColor.clearColor;
  window.contentView = view;
  NSBitmapImageRep* offered = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
  const NSInteger wide = static_cast<NSInteger>(size.width * 2);
  const NSInteger high = static_cast<NSInteger>(size.height * 2);
  NSBitmapImageRep* rep = offered;
  if (rep == nil || rep.pixelsWide != wide || rep.pixelsHigh != high) {
    rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr
                                                   pixelsWide:wide
                                                   pixelsHigh:high
                                                bitsPerSample:8
                                              samplesPerPixel:4
                                                     hasAlpha:YES
                                                     isPlanar:NO
                                               colorSpaceName:NSCalibratedRGBColorSpace
                                                  bytesPerRow:0
                                                 bitsPerPixel:0];
    rep.size = size;
    rep = [rep bitmapImageRepByRetaggingWithColorSpace:[NSColorSpace sRGBColorSpace]];
  }
  [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
  NSData* data = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
  return data != nil && [data writeToFile:path atomically:YES];
}

}  // namespace

int main() {
  @autoreleasepool {
    [NSApplication sharedApplication];
    NSFileManager* files = NSFileManager.defaultManager;
    NSString* dir = @"build/visual/app";
    [files createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    std::vector<std::string> nomes;
    for (int index = 0; index < kEstadoCount; ++index) {
      nomes.emplace_back(kEstados[index]);
    }
    nomes.emplace_back("permissões e download");
    for (const std::string& nome : nomes) {
      NSView* view = nil;
      NSSize size = NSZeroSize;
      if (trayState(nome)) {
        FalaTrayView* tray = [[FalaTrayView alloc] initWithFrame:NSZeroRect];
        [tray setTray:trayFor(nome)];
        size = [tray fittedSize];
        view = tray;
      } else if (gateState(nome)) {
        FalaGateView* gate = [[FalaGateView alloc] initWithFrame:NSZeroRect];
        [gate setPicture:cardPicture(nome)];
        size = [gate fittedSize];
        view = gate;
      } else {
        FalaCardView* card = [[FalaCardView alloc] initWithFrame:NSZeroRect];
        card.animates = NO;
        [card setPicture:cardPicture(nome)];
        size = [card fittedSize];
        view = card;
      }
      if (size.width < 1 || size.height < 1) {
        std::fprintf(stderr, "%s sem tamanho\n", nome.c_str());
        return 1;
      }
      NSString* file = [[NSString stringWithUTF8String:nome.c_str()] stringByAppendingPathExtension:@"png"];
      NSString* path = [dir stringByAppendingPathComponent:file];
      if (!saveView(view, size, path)) {
        std::fprintf(stderr, "não gravei %s\n", nome.c_str());
        return 1;
      }
    }
  }
  return 0;
}
