#pragma once

#include "fala/ports.hpp"

#include <cstdint>
#include <memory>

namespace fala {

class AxField : public Field {
 public:
  AxField();
  ~AxField() override;
  Capture capture() override;
  Still still(FieldToken token) override;
  WriteOutcome write_and_read_back(FieldToken token, const PlainText& text) override;
  void prepare_insertion(FieldToken token, const PlainText& text) override;
  void finish_insertion(bool entered) override;
  std::optional<FieldRect> inserted_bounds() const override;

 private:
  struct Held;
  std::unique_ptr<Held> held_;
  std::uint64_t next_ = 1;
  struct PendingInsert {
    std::uint64_t token = 0;
    long location = 0;
    long length = 0;
    bool armed = false;
  };
  PendingInsert pending_{};
  std::optional<FieldRect> inserted_{};
};

}  // namespace fala
