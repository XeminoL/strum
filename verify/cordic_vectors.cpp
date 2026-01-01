#include <cstdio>
#include <random>
#include <vector>

#include "strum_model.hpp"

int main() {
  constexpr int kRandom = 50000;
  constexpr int64_t kLo = -(1 << 19), kHi = (1 << 19) - 1;
  std::vector<std::pair<int64_t, int64_t>> in = {
      {0, 0}, {kHi, 0}, {kLo, 0}, {0, kHi}, {0, kLo}, {kLo, kLo}, {kHi, kHi}, {kLo, kHi}, {kHi, kLo}, {-1, -1}, {-1, 0}, {1, -1}};
  std::mt19937_64 rng(1025);
  std::uniform_int_distribution<int64_t> u(kLo, kHi);
  for (int i = 0; i < kRandom; ++i) in.push_back({u(rng), u(rng)});
  for (auto [x, y] : in) {
    strum::Polar p = strum::cordic(x, y);
    std::printf("%05llx%05llx%04x%06x\n", static_cast<unsigned long long>(x & 0xFFFFF), static_cast<unsigned long long>(y & 0xFFFFF),
                p.angle, static_cast<unsigned>(p.mag) & 0x1FFFFF);
  }
  return 0;
}