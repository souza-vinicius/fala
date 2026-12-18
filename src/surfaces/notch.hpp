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

}  // namespace fala
