#pragma once

#include "fala/ports.hpp"

#include <cstddef>
#include <memory>
#include <vector>

namespace fala {

// Nível de uma tomada, só números. Quadros de 30 ms em PCM de 16 bits a 16 kHz.
struct AudioLevel {
  double floor_db = -120;  // ruído da sala: o quadro no percentil 20
  double peak_db = -120;   // o quadro mais alto
  int voiced_ms = 0;       // tempo em quadros com voz
};

AudioLevel measure_level(const Audio& audio);
// Níveis de 0 a 1 dos últimos quadros de 30 ms, do mais antigo ao mais novo. Desenham a onda de
// Ouvindo e não saem da memória.
std::vector<float> voice_levels(const std::vector<unsigned char>& bytes, std::size_t count);
// Sem fala: menos de kMinSpeechMs em quadros com voz. Um quadro tem voz quando passa de
// kVoiceLoudDb, ou quando passa de kVoiceQuietDb e fica kVoiceAboveFloorDb acima do ruído.
bool samples_silent(const Audio& audio);
void keep_captured(std::vector<unsigned char>& dest, const unsigned char* data, std::size_t size);

class DeviceMic : public Mic {
 public:
  DeviceMic();
  ~DeviceMic() override;
  void start() override;
  Audio stop() override;
  bool silent(const Audio& audio) override;
  // Os níveis da tomada em curso. Vazio fora de Ouvindo.
  std::vector<float> levels(std::size_t count);

 private:
  struct Recorder;
  std::unique_ptr<Recorder> recorder_;
};

}  // namespace fala
