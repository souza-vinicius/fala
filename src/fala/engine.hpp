#pragma once

#include "fala/limits.hpp"
#include "fala/root.hpp"

#include <optional>

namespace fala {

struct EngineLife;

class Engine : public Top, public TrayWindow, public Gate {
 public:
  Engine(Deps deps, Draw draw);
  ~Engine() override;
  Picture gesture(Source source, Edge edge, Instant now) override;
  Picture cancel(Instant now) override;
  Picture chord(Instant now) override;
  Picture cola(ClipId id, Instant now) override;
  TrayView view(Instant now) override;
  CopyResult copy(ClipId id) override;
  TrayView erase(ClipId id, Instant now) override;
  TrayView undo(Instant now) override;
  TrayView commit_erase(Instant now) override;
  TrayView set_shortcut(Key key, Instant now) override;
  Picture pull() override;
  FirstScreen first_screen() override;
  Picture recheck() override;
  Picture begin() override;

 private:
  Picture picture(bool chime, Accent accent) const;
  void advance(Instant now);
  void end_listening(Instant now);
  void on_transcript(TakeId id, Transcript transcript);
  enum class CommitEnd { delivered, held };
  CommitEnd commit(const PlainText& text, const Aim& aim);
  void admit(Clip clip);
  const Clip* find(ClipId id) const;
  void prune(Instant now);
  void release_held(Instant now);
  void drop_held();
  std::vector<Clip> ranked(Instant now);
  std::set<Blocker> blockers(Source source) const;
  std::set<Key> listen_keys() const;
  Duration age(Instant now, Instant born) const;
  void refresh_gate();
  void note_model();
  void settle_ready();

  Deps deps_;
  Draw draw_;
  std::shared_ptr<EngineLife> life_;
  Limits limits_;
  State state_;
  GateView gate_ = GateClear{};
  Instant now_{};
  int depth_ = 0;
  TakeId next_id_ = 1;
  bool model_armed_ = false;
  bool hold_permissions_ = false;
  struct HeldErase {
    Clip clip;
    std::size_t index = 0;
    Instant until{};
  };
  std::optional<HeldErase> held_;
  TrayNotice notice_ = TrayNotice::none;
  Instant notice_until_{};
  bool copy_flash_ = false;
};

}  // namespace fala
