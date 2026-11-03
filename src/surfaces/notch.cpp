#include "surfaces/notch.hpp"

#include <chrono>
#include <string>

namespace fala {
namespace {

const char* idle_line(Notice notice) {
  if (std::holds_alternative<NoticeDelivered>(notice)) {
    return "Entregue";
  }
  if (std::holds_alternative<NoticeHeld>(notice)) {
    return "O texto não entrou no campo.";
  }
  if (const auto* discarded = std::get_if<NoticeDiscarded>(&notice)) {
    switch (discarded->why) {
      case DiscardWhy::cancelled:
        return "A tomada foi descartada.";
      case DiscardWhy::empty_audio:
        return "Não havia fala.";
      case DiscardWhy::model_failed:
        return "O modelo falhou.";
    }
    return "";
  }
  if (std::holds_alternative<NoticePassword>(notice)) {
    return "O Fala! não dita ali.";
  }
  return "";
}

std::string phrase_for(const Picture& picture, ClipId id) {
  for (const auto& clip : picture.front) {
    if (clip.id == id) {
      return clip.text.value();
    }
  }
  return {};
}

std::string remaining_meta(Duration left) {
  auto seconds = std::chrono::duration_cast<std::chrono::seconds>(left);
  if (seconds.count() < 0) {
    seconds = std::chrono::seconds::zero();
  }
  return "faltam " + std::to_string(seconds.count()) + " s";
}

}  // namespace

Picture notch_edge(Top& top, Edge edge, Instant now) {
  return top.gesture(Source::notch(), edge, now);
}

Picture menu_bar_edge(Top& top, Edge edge, Instant now) { return notch_edge(top, edge, now); }

Picture notch_cancel(Top& top, Instant now) { return top.cancel(now); }

Picture notch_cola(Top& top, ClipId id, Instant now) { return top.cola(id, now); }

NotchPaint paint_notch(const Picture& picture) {
  NotchPaint paint;
  paint.chime = picture.chime;
  if (const auto* listening = std::get_if<CardListening>(&picture.card)) {
    paint.line = "Ouvindo";
    paint.phrase = "Fale a sua tomada.";
    paint.heard = listening->heard;
    if (const auto* left = std::get_if<RemainingLeft>(&listening->remaining)) {
      paint.meta = remaining_meta(left->left);
    }
    return paint;
  }
  if (std::holds_alternative<CardWriting>(picture.card)) {
    paint.line = "Escrevendo";
    paint.phrase = "O texto entra no campo ativo.";
    return paint;
  }
  const auto& notice = std::get<CardIdle>(picture.card).notice;
  if (std::holds_alternative<NoticeNone>(notice)) {
    paint.lens = true;
    return paint;
  }
  if (const auto* delivered = std::get_if<NoticeDelivered>(&notice)) {
    paint.line = "Entregue";
    paint.meta = "no campo ativo";
    paint.phrase = phrase_for(picture, delivered->clip);
    return paint;
  }
  if (const auto* held = std::get_if<NoticeHeld>(&notice)) {
    paint.line = "O texto não entrou no campo.";
    paint.sub = "O texto ficou na bandeja.";
    paint.phrase = phrase_for(picture, held->clip);
    paint.control = "cola";
    return paint;
  }
  if (const auto* missed = std::get_if<NoticeColaDidNotEnter>(&notice)) {
    paint.line = "O texto não entrou no campo.";
    paint.phrase = phrase_for(picture, missed->clip);
    return paint;
  }
  paint.line = idle_line(notice);
  return paint;
}

CardPaint paint_card(const Picture& picture) {
  const auto line = paint_notch(picture);
  CardPaint card;
  card.ground = "preto";
  card.line = line.line;
  card.meta = line.meta;
  card.phrase = line.phrase;
  card.sub = line.sub;
  card.control = line.control;
  card.heard = line.heard;
  card.lens = line.lens;
  card.chime = picture.chime;
  card.fits_camera_line = std::holds_alternative<CardListening>(picture.card);
  card.accent = picture.accent;
  return card;
}

}  // namespace fala
