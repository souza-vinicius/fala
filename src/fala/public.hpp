#pragma once

#include "fala/types.hpp"

namespace fala {

class Top {
 public:
  virtual ~Top() = default;
  virtual Picture gesture(Source source, Edge edge, Instant now) = 0;
  virtual Picture cancel(Instant now) = 0;
  virtual Picture cola(ClipId id, Instant now) = 0;
  // Outra tecla desceu enquanto a tomada está Ouvindo. Com a tecla da tomada ainda apertada, é um
  // acorde: a tomada termina sem texto e sem aviso. A tecla nunca é engolida.
  virtual Picture chord(Instant now) = 0;
};

class TrayWindow {
 public:
  virtual ~TrayWindow() = default;
  virtual TrayView view(Instant now) = 0;
  virtual CopyResult copy(ClipId id) = 0;
  // delete no mapa. delete é palavra da linguagem.
  virtual TrayView erase(ClipId id, Instant now) = 0;
  virtual TrayView undo(Instant now) = 0;
  virtual TrayView commit_erase(Instant now) = 0;
  virtual TrayView set_shortcut(Key key, Instant now) = 0;
};

class Gate {
 public:
  virtual ~Gate() = default;
  virtual Picture pull() = 0;
  virtual FirstScreen first_screen() = 0;
  virtual Picture recheck() = 0;
  // Começar, na janela Pronto, ou Continuar, nas permissões.
  virtual Picture begin() = 0;
};

}  // namespace fala
