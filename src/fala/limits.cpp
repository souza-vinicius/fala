#include "fala/limits.hpp"

#include <fstream>
#include <regex>
#include <sstream>
#include <stdexcept>
#include <unordered_map>

namespace fala {
namespace {

std::string section(const std::string& text, const std::string& begin, const std::string& end) {
  const auto start = text.find(begin);
  if (start == std::string::npos) {
    throw std::runtime_error("prd sem " + begin);
  }
  const auto stop = text.find(end, start + begin.size());
  if (stop == std::string::npos) {
    throw std::runtime_error("prd sem " + end);
  }
  return text.substr(start, stop - start);
}

std::string capture(const std::string& text, const char* pattern) {
  std::smatch match;
  if (!std::regex_search(text, match, std::regex(pattern))) {
    throw std::runtime_error(std::string("prd sem ") + pattern);
  }
  return match[1].str();
}

std::size_t count_word(const std::string& word) {
  static const std::unordered_map<std::string, std::size_t> words = {
      {"um", 1},   {"uma", 1}, {"dois", 2}, {"duas", 2}, {"três", 3}, {"tres", 3},
      {"quatro", 4}, {"cinco", 5}, {"seis", 6}, {"sete", 7}, {"oito", 8},
      {"nove", 9}, {"dez", 10},
  };
  const auto found = words.find(word);
  if (found == words.end()) {
    throw std::runtime_error("prd com quantidade fora do leitor: " + word);
  }
  return found->second;
}

}  // namespace

Limits Limits::read(const std::string& path) {
  std::ifstream input(path);
  if (!input) {
    throw std::runtime_error("prd ausente: " + path);
  }
  std::stringstream buffer;
  buffer << input.rdbuf();
  const auto requisitos = section(buffer.str(), "## Requisitos", "## Fora de escopo");
  Limits limits;
  limits.prazo_ = std::chrono::duration_cast<Duration>(
      std::chrono::hours(std::stoll(capture(requisitos, "some (\\d+) horas depois de nascer"))));
  limits.teto_ = static_cast<std::size_t>(std::stoull(capture(requisitos, "passa de (\\d+) recortes")));
  limits.card_ = count_word(capture(requisitos, "mostra os (\\S+) recortes mais recentes"));
  limits.show_remaining_ = std::chrono::duration_cast<Duration>(
      std::chrono::seconds(std::stoll(capture(requisitos, "A partir de (\\d+) segundos em Ouvindo"))));
  limits.ceiling_ = std::chrono::duration_cast<Duration>(
      std::chrono::seconds(std::stoll(capture(requisitos, "aos (\\d+) segundos a tomada termina"))));
  return limits;
}

}  // namespace fala
