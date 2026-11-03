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

 private:
  struct Held;
  std::unique_ptr<Held> held_;
  std::uint64_t next_ = 1;
};

}  // namespace fala
