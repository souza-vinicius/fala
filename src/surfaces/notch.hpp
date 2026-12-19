#pragma once

#include "fala/public.hpp"

#include <string>

namespace fala {

Picture notch_edge(Top& top, Edge edge, Instant now);
Picture menu_bar_edge(Top& top, Edge edge, Instant now);
Picture notch_cancel(Top& top, Instant now);
Picture notch_cola(Top& top, ClipId id, Instant now);

struct NotchPaint {
  const char* line = "";
  std::string meta;
  std::string phrase;
  std::string sub;
  const char* control = "";
  std::string foot_left;
  std::string foot_right;
  double heard = 0;
  bool lens = false;
  bool chime = false;
};

struct CardPaint {
  const char* ground = "preto";
  const char* line = "";
  std::string meta;
  std::string phrase;
  std::string sub;
  const char* control = "";
  std::string foot_left;
  std::string foot_right;
  double heard = 0;
  bool lens = false;
  bool chime = false;
  bool fits_camera_line = false;
  Accent accent;
};

NotchPaint paint_notch(const Picture& picture);
CardPaint paint_card(const Picture& picture);

// Subir recolhe o cartão aberto ao ocioso, no notch e no HUD, sem mexer na tomada.
// Há o que recolher quando o cartão não é o ocioso vazio: sem aviso e sem recortes.
bool can_fold(const Picture& picture);
// O cartão recolhido continua recolhido na imagem seguinte? Não quando uma tomada nova começa,
// porque o cartão dela desce sozinho, e não quando não sobra cartão para trazer de volta.
bool fold_holds(const Picture& before, const Picture& after);

}  // namespace fala
