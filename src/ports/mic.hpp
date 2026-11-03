#pragma once

#include "fala/ports.hpp"

#include <cstddef>
#include <memory>
#include <vector>

namespace fala {

bool samples_silent(const Audio& audio);
void keep_captured(std::vector<unsigned char>& dest, const unsigned char* data, std::size_t size);

class DeviceMic : public Mic {
 public:
  DeviceMic();
  ~DeviceMic() override;
  void start() override;
  Audio stop() override;
  bool silent(const Audio& audio) override;

 private:
  struct Recorder;
  std::unique_ptr<Recorder> recorder_;
};

}  // namespace fala
