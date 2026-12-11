#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

#include "fala/ports.hpp"
#include "fala/types.hpp"
#include "shell/card_view.h"
#include "shell/draw.h"
#include "shell/menu_bar.h"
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
    picture.gate = fala::GateFetching{0.62, 3};
    return picture;
  }
  if (nome == "download falhou") {
    picture.gate = fala::GateFetchFailed{};
    return picture;
  }
  if (nome == "download pronto") {
    picture.gate = fala::GateReady{};
    return picture;
  }
  if (nome == "permissões") {
    picture.gate = fala::GateBlocked{{fala::Blocker::microphone, fala::Blocker::accessibility}};
    return picture;
  }
  if (nome == "permissões com 1 de 2") {
    picture.gate = fala::GateBlocked{{fala::Blocker::accessibility}};
    return picture;
  }
  if (nome == "recortes no cartão com Colado") {
    return cardPicture("recortes no cartão");
  }
  std::fprintf(stderr, "estado sem cartão: %s\n", nome.c_str());
  std::exit(1);
}

fala::TrayView trayFor(const std::string& nome) {
  fala::TrayView tray;
  tray.shortcut = fala::Key{kVK_RightOption};
  if (nome == "bandeja aviso copiado") {
    tray.notice = fala::TrayNotice::copied;
  }
  if (nome == "bandeja aviso apagado") {
    tray.notice = fala::TrayNotice::erased;
  }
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
  return nome == "download em curso" || nome == "download falhou" || nome == "download pronto" || nome == "permissões" ||
         nome == "permissões com 1 de 2";
}

bool trayState(const std::string& nome) {
  return nome == "bandeja com recortes" || nome == "bandeja vazia" || nome == "bandeja aviso copiado" ||
         nome == "bandeja aviso apagado";
}

bool hudState(const std::string& nome) { return nome.rfind("hud ", 0) == 0; }

std::string cardDoHud(const std::string& nome) {
  if (nome == "hud ouvindo") return "ouvindo";
  if (nome == "hud escrevendo") return "escrevendo";
  if (nome == "hud entregue") return "entregue";
  if (nome == "hud guardada") return "guardada";
  if (nome == "hud descartada falha do modelo") return "descartada falha do modelo";
  return "senha";
}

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
  FalaTextLogBegin();
  [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
  NSData* data = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
  return data != nil && [data writeToFile:path atomically:YES];
}

}  // namespace

int main() {
  @autoreleasepool {
    [NSApplication sharedApplication];
    {
      // Uma frase longa no HUD e na linha do recorte termina em reticências e cabe na largura.
      NSFont* font = [NSFont systemFontOfSize:11];
      NSString* curta = @"Chego em dez minutos.";
      NSString* longa = @"Aviso ao time que o deploy ficou para amanhã e que a revisão do contrato sai na sexta.";
      NSString* cabe = FalaFit(longa, font, 212, 0);
      if (![FalaFit(curta, font, 212, 0) isEqualToString:curta] || ![cabe hasSuffix:@"…"] ||
          FalaMeasure(cabe, font, 0).width > 212 || [cabe hasSuffix:@" …"] ||
          ![longa hasPrefix:[cabe substringToIndex:cabe.length - 1]]) {
        std::fprintf(stderr, "FalaFit não ajustou a frase longa: %s\n", cabe.UTF8String);
        return 1;
      }
    }
    {
      // Na bandeja, a frase longa termina em reticências antes de copiar e não passa por baixo dos botões.
      const std::string longa =
          "Certo, diante desses pontos que você falou, qual que é a sugestão que você me dá para seguir com o projeto?";
      fala::TrayView longTray;
      longTray.shortcut = fala::Key{kVK_RightOption};
      longTray.rows.push_back({clip(1, longa.c_str()), std::chrono::duration_cast<fala::Duration>(std::chrono::hours(24))});
      FalaTrayView* tray = [[FalaTrayView alloc] initWithFrame:NSZeroRect];
      [tray setTray:longTray];
      const NSSize size = [tray fittedSize];
      [NSFileManager.defaultManager createDirectoryAtPath:@"build/visual" withIntermediateDirectories:YES
                                              attributes:nil error:nil];
      const BOOL gravou = saveView(tray, size, @"build/visual/bandeja-frase-longa.png");
      NSData* json = [FalaTextLogJSON() dataUsingEncoding:NSUTF8StringEncoding];
      FalaTextLogEnd();
      NSDictionary* log = json == nil ? nil : [NSJSONSerialization JSONObjectWithData:json options:0 error:nil];
      const CGFloat limit = size.width - 22 - 55 - 12;
      NSString* prefix = [[NSString stringWithUTF8String:longa.c_str()] substringToIndex:20];
      BOOL achou = NO;
      for (NSDictionary* item in log[@"textos"]) {
        NSString* texto = item[@"texto"];
        if (![texto hasPrefix:prefix]) {
          continue;
        }
        achou = YES;
        const CGFloat right = [item[@"x"] doubleValue] + [item[@"largura"] doubleValue];
        if (![texto hasSuffix:@"…"] || right > limit + 0.01) {
          std::fprintf(stderr, "a frase longa da bandeja invade os botões: %s termina em %.2f, limite %.2f\n",
                       texto.UTF8String, right, limit);
          return 1;
        }
      }
      if (!gravou || !achou) {
        std::fprintf(stderr, "não desenhei a bandeja com frase longa\n");
        return 1;
      }
    }
    NSFileManager* files = NSFileManager.defaultManager;
    NSString* dir = @"build/visual/app";
    [files createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    std::vector<std::string> nomes;
    for (int index = 0; index < kEstadoCount; ++index) {
      nomes.emplace_back(kEstados[index]);
    }
    for (const std::string& nome : nomes) {
      NSView* view = nil;
      NSSize size = NSZeroSize;
      if (nome == "bandeja vazia") {
        FalaTrayView* tray = [[FalaTrayView alloc] initWithFrame:NSZeroRect];
        [tray setTray:trayFor(nome)];
        size = [tray fittedSize];
        view = tray;
      } else if (trayState(nome)) {
        FalaTrayView* tray = [[FalaTrayView alloc] initWithFrame:NSZeroRect];
        [tray setTray:trayFor(nome)];
        size = [tray fittedSize];
        view = tray;
      } else if (gateState(nome)) {
        FalaGateView* gate = [[FalaGateView alloc] initWithFrame:NSZeroRect];
        [gate setPicture:cardPicture(nome)];
        size = [gate fittedSize];
        view = gate;
      } else if (hudState(nome)) {
        FalaHudView* hud = [[FalaHudView alloc] initWithFrame:NSZeroRect];
        [hud setPicture:cardPicture(cardDoHud(nome))];
        size = [hud fittedSize];
        view = hud;
      } else if (nome == "menu da barra") {
        FalaMenuPanelView* menu = [[FalaMenuPanelView alloc] initWithFrame:NSZeroRect];
        fala::Picture menuPicture = cardPicture("ocioso");
        menuPicture.tray_count = 4;
        menuPicture.listen.insert(fala::Key{kVK_RightOption});
        [menu setPicture:menuPicture];
        size = [menu fittedSize];
        view = menu;
      } else if (nome == "item da barra") {
        FalaStatusMarkView* item = [[FalaStatusMarkView alloc] initWithFrame:NSZeroRect];
        size = [item fittedSize];
        view = item;
      } else if (nome == "ícone do Dock") {
        FalaDockIconView* icon = [[FalaDockIconView alloc] initWithFrame:NSZeroRect];
        size = [icon fittedSize];
        view = icon;
      } else {
        FalaCardView* card = [[FalaCardView alloc] initWithFrame:NSZeroRect];
        card.animates = NO;
        card.showsLens = nome == "ocioso";
        if (nome == "recortes no cartão com Colado") {
          card.pastedIdent = 1;
        }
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
      const BOOL gravou = saveView(view, size, path);
      NSString* json = FalaTextLogJSON();
      FalaTextLogEnd();
      if (!gravou) {
        std::fprintf(stderr, "não gravei %s\n", nome.c_str());
        return 1;
      }
      NSString* jsonPath = [[path stringByDeletingPathExtension] stringByAppendingPathExtension:@"json"];
      if (![json writeToFile:jsonPath atomically:YES encoding:NSUTF8StringEncoding error:nil]) {
        std::fprintf(stderr, "não gravei o inventário de %s\n", nome.c_str());
        return 1;
      }
    }
  }
  return 0;
}
