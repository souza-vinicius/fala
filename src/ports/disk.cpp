#include "ports/disk.hpp"

#include <CoreServices/CoreServices.h>

#include <cstdint>
#include <fstream>
#include <stdexcept>
#include <utility>

namespace fala {
namespace {

void exclude_from_time_machine(const std::filesystem::path& directory) {
  const auto bytes = directory.string();
  CFURLRef url = CFURLCreateFromFileSystemRepresentation(
      kCFAllocatorDefault, reinterpret_cast<const UInt8*>(bytes.data()),
      static_cast<CFIndex>(bytes.size()), true);
  if (url == nullptr) {
    throw std::runtime_error("bandeja sem pasta");
  }
  const OSStatus status = CSBackupSetItemExcluded(url, true, false);
  CFRelease(url);
  if (status != noErr) {
    throw std::runtime_error("bandeja sem exclusão");
  }
}

void write_u64(std::ostream& out, std::uint64_t value) {
  for (int shift = 0; shift < 8; ++shift) {
    const char byte = static_cast<char>((value >> (8 * shift)) & 0xff);
    out.write(&byte, 1);
  }
}

std::uint64_t read_u64(std::istream& in) {
  std::uint64_t value = 0;
  for (int shift = 0; shift < 8; ++shift) {
    char byte = 0;
    in.read(&byte, 1);
    if (!in) {
      throw std::runtime_error("bandeja cortada");
    }
    value |= static_cast<std::uint64_t>(static_cast<unsigned char>(byte)) << (8 * shift);
  }
  return value;
}

}  // namespace

std::filesystem::path tray_directory(const std::filesystem::path& home) {
  return home / "Library" / "Application Support" / "Fala" / "bandeja";
}

std::filesystem::path model_directory(const std::filesystem::path& home) {
  return home / "Library" / "Application Support" / "Fala" / "modelo";
}

FileTray::FileTray(std::filesystem::path directory) : directory_(std::move(directory)) {
  std::filesystem::create_directories(directory_);
  exclude_from_time_machine(directory_);
}

std::vector<Clip> FileTray::load() {
  const auto path = directory_ / "bandeja";
  if (!std::filesystem::exists(path)) {
    return {};
  }
  std::ifstream in(path, std::ios::binary);
  if (!in) {
    throw std::runtime_error("bandeja ilegível");
  }
  const auto count = read_u64(in);
  std::vector<Clip> clips;
  clips.reserve(static_cast<std::size_t>(count));
  for (std::uint64_t index = 0; index < count; ++index) {
    const auto id = read_u64(in);
    const auto born_ms = static_cast<std::int64_t>(read_u64(in));
    const auto size = read_u64(in);
    std::string text(static_cast<std::size_t>(size), '\0');
    in.read(text.data(), static_cast<std::streamsize>(size));
    if (!in) {
      throw std::runtime_error("bandeja cortada");
    }
    auto plain = accept_plain(std::move(text));
    if (!plain) {
      throw std::runtime_error("recorte ilegível");
    }
    const auto born = std::chrono::duration_cast<Instant::clock::duration>(std::chrono::milliseconds(born_ms));
    clips.push_back(Clip{id, std::move(*plain), Instant{born}});
  }
  return clips;
}

void FileTray::replace_all(const std::vector<Clip>& clips) {
  const auto path = directory_ / "bandeja";
  const auto temporary = directory_ / "bandeja.parcial";
  {
    std::ofstream out(temporary, std::ios::binary | std::ios::trunc);
    if (!out) {
      throw std::runtime_error("bandeja sem escrita");
    }
    write_u64(out, clips.size());
    for (const auto& clip : clips) {
      write_u64(out, clip.id);
      const auto born = std::chrono::duration_cast<std::chrono::milliseconds>(clip.born.time_since_epoch());
      write_u64(out, static_cast<std::uint64_t>(born.count()));
      write_u64(out, clip.text.value().size());
      out.write(clip.text.value().data(), static_cast<std::streamsize>(clip.text.value().size()));
    }
    if (!out) {
      throw std::runtime_error("bandeja sem escrita");
    }
  }
  std::filesystem::rename(temporary, path);
}

}  // namespace fala
