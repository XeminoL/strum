#include <cstdio>
#include <random>
#include <vector>

using i128 = __int128;
using u128 = unsigned __int128;

constexpr int kRandom = 20000;
constexpr int kNumBits = 96;
constexpr int kDenBits = 68;

static void hex(u128 v, int bits) {
  for (int d = (bits + 3) / 4 - 1; d >= 0; --d) std::printf("%x", static_cast<unsigned>((v >> (4 * d)) & 15));
}

static u128 mask(int bits) { return (u128(1) << bits) - 1; }

int main() {
  std::mt19937_64 rng(1026);
  auto wide = [&](int bits, int drop) {
    u128 v = (u128(rng()) << 64) | rng();
    v &= mask(bits);
    i128 s = (v >> (bits - 1)) ? i128(v | ~mask(bits)) : i128(v);
    return s >> drop;
  };
  std::vector<std::pair<i128, i128>> in = {{0, 1}, {7, 0}, {-7, 2}, {7, -2}, {-7, -2}, {(i128(1) << 95) - 1, 1},
                                          {(i128(1) << 95) - 1, (i128(1) << 67) - 1}, {-(i128(1) << 94), 3}};
  for (int i = 0; i < kRandom; ++i) in.push_back({wide(kNumBits, rng() % 64), wide(kDenBits, rng() % 60)});
  for (auto [n, d] : in) {
    i128 q = d == 0 ? 0 : n / d;
    hex(u128(n) & mask(kNumBits), kNumBits);
    hex(u128(d) & mask(kDenBits), 72);
    hex(u128(q) & mask(kNumBits), kNumBits);
    std::printf("\n");
  }
  return 0;
}