#include "surfaces/gate.hpp"

namespace fala {
namespace {

bool has(const std::set<Blocker>& missing, Blocker blocker) { return missing.count(blocker) != 0; }

bool permission(const std::set<Blocker>& missing) {
  return has(missing, Blocker::microphone) || has(missing, Blocker::accessibility) ||
         has(missing, Blocker::input_monitoring);
}

}  // namespace

GateCopy paint_gate(const GateView& gate) {
  GateCopy copy;
  if (const auto* failed = std::get_if<GateFetchFailed>(&gate)) {
    (void)failed;
    copy.lines.push_back("O download falhou.");
    copy.control = "Tentar de novo";
    return copy;
  }
  const auto* blocked = std::get_if<GateBlocked>(&gate);
  if (blocked == nullptr) {
    return copy;
  }
  const auto& missing = blocked->missing;
  if (permission(missing)) {
    if (has(missing, Blocker::microphone)) {
      copy.lines.push_back("O microfone deixa o Fala! ouvir a tomada.");
    }
    if (has(missing, Blocker::accessibility)) {
      copy.lines.push_back("A acessibilidade deixa o Fala! escrever no campo ativo.");
    }
    if (has(missing, Blocker::input_monitoring)) {
      copy.lines.push_back("O monitoramento de entrada deixa o Fala! reconhecer a Option direita.");
    }
    if (has(missing, Blocker::model)) {
      copy.lines.push_back("O Fala! precisa do modelo neste Mac.");
      copy.control = "Baixar";
    }
    return copy;
  }
  if (has(missing, Blocker::model)) {
    copy.lines.push_back("O Fala! precisa do modelo neste Mac.");
    copy.control = "Baixar";
  }
  return copy;
}

}  // namespace fala
