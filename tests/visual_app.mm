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

// Alturas da onda na referência, em pontos. O nível de cada barra é (altura - 4) / alcance.
const int kOndaOuvindo[] = {7,  10, 9,  10, 13, 17, 11, 25, 22, 24, 17, 17, 22, 25, 24, 28, 16, 28, 28, 22,
                            13, 20, 18, 16, 20, 31, 23, 24, 25, 20, 21, 17, 21, 22, 12, 11, 12, 11, 12, 8};
const int kOndaFalta[] = {8,  12, 13, 13, 18, 18, 16, 19, 13, 14, 14, 21, 14, 26, 29, 18, 24, 24, 16, 31,
                          34, 20, 31, 30, 32, 25, 16, 27, 17, 26, 13, 24, 13, 12, 20, 9,  12, 12, 8,  8};
const int kOndaHud[] = {8,  9,  10, 14, 10, 11, 15, 12, 13, 14, 11, 23, 19, 14, 14, 20, 27,
                        16, 24, 19, 12, 26, 17, 22, 18, 17, 10, 20, 17, 17, 14, 10, 7,  7};

template <std::size_t N>
NSArray<NSNumber*>* levelsFrom(const int (&heights)[N], double reach) {
  NSMutableArray<NSNumber*>* levels = [NSMutableArray arrayWithCapacity:N];
  for (std::size_t index = 0; index < N; ++index) {
    [levels addObject:@((heights[index] - 4) / reach)];
  }
  return levels;
}

constexpr std::uint64_t kModeloBytes = 5600000000ULL;
const std::string kEscuro = " escuro";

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
    picture.card = fala::CardListening{fala::RemainingHidden{}, 7.0 / 30.0};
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
    auto taken = clip(2, "O relatório fica para amanhã.");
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
    picture.front.push_back(clip(2, "O relatório fica para amanhã."));
    picture.front.push_back(clip(3, "Padaria perto do escritório"));
    picture.tray_count = 4;
    picture.listen.insert(fala::Key{kVK_RightOption});
    return picture;
  }
  if (nome == "download antes do clique") {
    picture.gate = fala::GateBlocked{{fala::Blocker::model}};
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
  if (nome != "bandeja aviso apagado") {
    tray.rows.push_back({clip(2, "O relatório fica para amanhã."), prazo - std::chrono::minutes(2)});
  }
  tray.rows.push_back({clip(3, "Padaria perto do escritório"), prazo - std::chrono::minutes(63)});
  tray.rows.push_back(
      {clip(4, "Oi, segue o texto que comentei na reunião."), prazo - std::chrono::minutes(300)});
  tray.rows.push_back({clip(5, "A reunião passou para quinta às 15h."), prazo - std::chrono::hours(22)});
  return tray;
}

bool gateState(const std::string& nome) {
  return nome == "download antes do clique" || nome == "download em curso" || nome == "download falhou" || nome == "download pronto" || nome == "permissões" ||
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
      // A frase para 16 pt antes do prazo, que tem 44 pt e fica a 20 pt da borda.
      const CGFloat limit = size.width - 20 - 44 - 16;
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
    for (const std::string& estado : nomes) {
      // As variantes escuras desenham a mesma vista com a aparência escura do macOS.
      const bool escuro = estado.size() > kEscuro.size() &&
                          estado.compare(estado.size() - kEscuro.size(), kEscuro.size(), kEscuro) == 0;
      const std::string nome = escuro ? estado.substr(0, estado.size() - kEscuro.size()) : estado;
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
        if (nome == "bandeja aviso copiado") {
          tray.hoverIdent = 2;
        }
        size = [tray fittedSize];
        view = tray;
      } else if (gateState(nome)) {
        FalaGateView* gate = [[FalaGateView alloc] initWithFrame:NSZeroRect];
        gate.totalBytes = kModeloBytes;
        [gate setPicture:cardPicture(nome)];
        size = [gate fittedSize];
        view = gate;
      } else if (hudState(nome)) {
        FalaHudView* hud = [[FalaHudView alloc] initWithFrame:NSZeroRect];
        hud.animates = NO;
        hud.levels = levelsFrom(kOndaHud, 24);
        [hud setPicture:cardPicture(cardDoHud(nome))];
        size = [hud fittedSize];
        view = hud;
      } else if (nome.rfind("menu da barra", 0) == 0) {
        FalaMenuPanelView* menu = [[FalaMenuPanelView alloc] initWithFrame:NSZeroRect];
        fala::Picture menuPicture = cardPicture(nome == "menu da barra ouvindo" ? "ouvindo" : "ocioso");
        menuPicture.tray_count = 4;
        menuPicture.front.clear();
        menuPicture.front.push_back(clip(1, "Chego em dez minutos."));
        menuPicture.listen.insert(fala::Key{kVK_RightOption});
        menu.folded = nome == "menu da barra recolhido";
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
        card.showsLens = YES;
        if (nome == "ouvindo") {
          card.levels = levelsFrom(kOndaOuvindo, 30);
        } else if (nome == "ouvindo com o tempo que falta") {
          card.levels = levelsFrom(kOndaFalta, 30);
        }
        if (nome == "recortes no cartão com Colado") {
          card.pastedIdent = 1;
        }
        // Recolhido pela seta de subir: o cartão de Guardada, ou a tomada em Ouvindo, à espera no ocioso.
        std::string base = nome;
        if (nome == "ocioso recolhido") {
          base = "guardada";
          card.folded = YES;
        } else if (nome == "ocioso recolhido ouvindo") {
          base = "ouvindo";
          card.folded = YES;
        }
        [card setPicture:cardPicture(base)];
        size = [card fittedSize];
        view = card;
      }
      // A aparência é sempre explícita: sem ela, a variante clara herda o modo do Mac que roda o teste.
      view.appearance = [NSAppearance appearanceNamed:escuro ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
      if (size.width < 1 || size.height < 1) {
        std::fprintf(stderr, "%s sem tamanho\n", estado.c_str());
        return 1;
      }
      NSString* file = [[NSString stringWithUTF8String:estado.c_str()] stringByAppendingPathExtension:@"png"];
      NSString* path = [dir stringByAppendingPathComponent:file];
      const BOOL gravou = saveView(view, size, path);
      NSString* json = FalaTextLogJSON();
      FalaTextLogEnd();
      if (!gravou) {
        std::fprintf(stderr, "não gravei %s\n", estado.c_str());
        return 1;
      }
      NSString* jsonPath = [[path stringByDeletingPathExtension] stringByAppendingPathExtension:@"json"];
      if (![json writeToFile:jsonPath atomically:YES encoding:NSUTF8StringEncoding error:nil]) {
        std::fprintf(stderr, "não gravei o inventário de %s\n", estado.c_str());
        return 1;
      }
    }
  }
  return 0;
}
