#pragma once

#include <cstdint>
#include <cstring>
#include <fstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace strum {

struct Wav {
  int rate = 0;
  int channels = 0;
  std::vector<int16_t> data;

  int16_t at(size_t frame, int ch) const { return data[frame * channels + ch]; }
  size_t frames() const { return channels ? data.size() / channels : 0; }
};

inline Wav readWav(const std::string& path) {
  std::ifstream f(path, std::ios::binary);
  if (!f) throw std::runtime_error("cannot open " + path);
  std::vector<char> b((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
  auto u16 = [&](size_t o) { uint16_t v; std::memcpy(&v, &b[o], 2); return v; };
  auto u32 = [&](size_t o) { uint32_t v; std::memcpy(&v, &b[o], 4); return v; };
  if (b.size() < 12 || std::memcmp(&b[0], "RIFF", 4) || std::memcmp(&b[8], "WAVE", 4)) throw std::runtime_error("not wav");
  Wav w;
  size_t o = 12;
  while (o + 8 <= b.size()) {
    uint32_t n = u32(o + 4);
    if (!std::memcmp(&b[o], "fmt ", 4)) {
      if (u16(o + 8) != 1 || u16(o + 22) != 16) throw std::runtime_error("need 16-bit pcm");
      w.channels = u16(o + 10);
      w.rate = static_cast<int>(u32(o + 12));
    } else if (!std::memcmp(&b[o], "data", 4)) {
      size_t len = std::min<size_t>(n, b.size() - o - 8);
      w.data.resize(len / 2);
      std::memcpy(w.data.data(), &b[o + 8], len / 2 * 2);
    }
    o += 8 + n + (n & 1);
  }
  if (!w.channels) throw std::runtime_error("no fmt chunk");
  return w;
}

}