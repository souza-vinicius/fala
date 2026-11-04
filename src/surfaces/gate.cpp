#include "surfaces/gate.hpp"

namespace fala {
namespace {

bool has(const std::set<Blocker>& missing, Blocker blocker) { return missing.count(blocker) != 0; }

void add_row(GateCopy& copy, Blocker blocker, const char* text) {
  copy.lines.push_back(text);
  copy.blockers.push_back(blocker);
}

bool permission(const std::set<Blocker>& missing) {
  return has(missing, Blocker::microphone) || has(missing, Blocker::accessibility) ||
         has(missing, Blocker::input_monitoring);
}

}  // namespace

GateCopy paint_gate(const GateView& gate) {
  GateCopy copy;
  if (std::holds_alternative<GateFetchFailed>(gate)) {
    copy.lines.push_back("O download falhou");
    copy.control = "Tentar de novo";
    return copy;
  }
  if (std::holds_alternative<GateReady>(gate)) {
    copy.lines.push_back("Pronto para ouvir");
    copy.control = "Começar";
    return copy;
  }
  const auto* blocked = std::get_if<GateBlocked>(&gate);
  if (blocked == nullptr) {
    return copy;
  }
  const auto& missing = blocked->missing;
  if (has(missing, Blocker::model) && !permission(missing)) {
    add_row(copy, Blocker::model, "O Fala! precisa do modelo neste Mac.");
    copy.control = "Baixar";
    return copy;
  }
  add_row(copy, Blocker::microphone, "Microfone");
  add_row(copy, Blocker::accessibility, "Acessibilidade");
  add_row(copy, Blocker::input_monitoring, "Monitoramento de entrada");
  copy.control = "Continuar";
  return copy;
}

}  // namespace fala
