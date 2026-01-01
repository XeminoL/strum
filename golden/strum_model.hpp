#pragma once

#include <array>
#include <cmath>
#include <cstdint>
#include <functional>
#include <numbers>
#include <vector>

namespace strum {

constexpr int kStrings = 6;
constexpr int kHarmonics = 2;
constexpr int kChannels = kStrings * kHarmonics;
constexpr int kWindow = 40;
constexpr int kUpdate = 5;
constexpr int kTableBits = 8;
constexpr int kBlockShift = 10;
constexpr int kStageTaps = 3;
constexpr int kWideBits = 36;
constexpr int kCordicBits = 20;
constexpr int kCordicSteps = 16;
constexpr int kMagShift = 12;
constexpr int kPhaseBits = 24;
constexpr int kQuotientFrac = 8;
constexpr int kScaleFrac = 24;
constexpr int kCentsMax = 32767;
constexpr int kResidualMax = 32767;
constexpr int kWeightShift = 20;
constexpr int kWeightBits = 28;
constexpr int kOpenMidi[kStrings] = {40, 45, 50, 55, 59, 64};
constexpr double kBlockSeconds = 0.02;

using i64 = int64_t;
using i128 = __int128;

struct Config {
  std::array<uint32_t, kChannels> inc{};
  std::array<uint32_t, kChannels> scale{};
  std::array<uint32_t, kChannels> weight{};
  uint32_t block = 960;
};

inline double midiHz(double midi, double a4 = 440.0) { return a4 * std::pow(2.0, (midi - 69.0) / 12.0); }

inline Config makeConfig(double fs, const std::array<double, kStrings>& targets) {
  Config c;
  c.block = static_cast<uint32_t>(std::lround(kBlockSeconds * fs));
  double t = c.block / fs;
  for (int s = 0; s < kStrings; ++s) {
    for (int i = 0; i < kHarmonics; ++i) {
      int ch = s * kHarmonics + i;
      int h = 1 + i;
      double f = h * targets[s];
      c.weight[ch] = static_cast<uint32_t>(h * h);
      c.inc[ch] = static_cast<uint32_t>(std::llround(f * 4294967296.0 / fs));
      double k = 2.0 * 1200.0 / std::log(2.0) / (65536.0 * (1 << kQuotientFrac) * t * f) * 100.0;
      c.scale[ch] = static_cast<uint32_t>(std::llround(k * (1 << kScaleFrac)));
    }
  }
  return c;
}

inline Config openConfig(double fs, double a4 = 440.0) {
  std::array<double, kStrings> t{};
  for (int s = 0; s < kStrings; ++s) t[s] = midiHz(kOpenMidi[s], a4);
  return makeConfig(fs, t);
}

inline int16_t quarterSine(int i) {
  return static_cast<int16_t>(std::lround(32767.0 * std::sin(2.0 * std::numbers::pi * (i + 0.5) / 1024.0)));
}

inline const std::array<int16_t, 256>& sineTable() {
  static const std::array<int16_t, 256> t = [] {
    std::array<int16_t, 256> a{};
    for (int i = 0; i < 256; ++i) a[i] = quarterSine(i);
    return a;
  }();
  return t;
}

inline int32_t sine10(uint32_t p) {
  const auto& t = sineTable();
  uint32_t q = (p >> 8) & 3, i = p & 255;
  int32_t v = (q & 1) ? t[255 - i] : t[i];
  return (q & 2) ? -v : v;
}

inline const std::array<int32_t, kCordicSteps>& atanTable() {
  static const std::array<int32_t, kCordicSteps> t = [] {
    std::array<int32_t, kCordicSteps> a{};
    for (int i = 0; i < kCordicSteps; ++i) a[i] = static_cast<int32_t>(std::lround(std::atan(std::ldexp(1.0, -i)) * 65536.0 / (2 * std::numbers::pi)));
    return a;
  }();
  return t;
}

inline i64 wrapSigned(i64 v, int bits) {
  i64 m = i64(1) << bits;
  v &= m - 1;
  return v >= (m >> 1) ? v - m : v;
}

inline int redundantSignBits(i64 v, int bits) {
  int n = 0;
  for (int b = bits - 2; b >= 0; --b) {
    if (((v >> b) & 1) != ((v >> (bits - 1)) & 1)) break;
    ++n;
  }
  return n;
}

struct Polar {
  uint32_t angle;
  int32_t mag;
};

inline Polar cordic(i64 x, i64 y) {
  uint32_t a = 0;
  if (x < 0) {
    x = -x;
    y = -y;
    a = 32768;
  }
  const auto& at = atanTable();
  for (int i = 0; i < kCordicSteps; ++i) {
    i64 nx, ny;
    if (y < 0) {
      nx = x - (y >> i);
      ny = y + (x >> i);
      a -= at[i];
    } else {
      nx = x + (y >> i);
      ny = y - (x >> i);
      a += at[i];
    }
    x = nx;
    y = ny;
  }
  return {a & 0xFFFF, static_cast<int32_t>(x)};
}

inline i128 divTrunc(i128 n, i128 d) { return d == 0 ? 0 : n / d; }

struct Result {
  int string;
  int cents;
  int level;
};

class Core {
 public:
  std::function<void(int, uint32_t)> onPhase;
  std::function<void(const Result&)> onResult;

  explicit Core(const Config& c) : cfg_(c) {}

  void push(int16_t x) {
    for (int ch = 0; ch < kChannels; ++ch) {
      uint32_t p = (phase_[ch] >> 22) & 1023;
      int32_t cs = sine10(p + 256), sn = sine10(p);
      accI_[ch] += i64(x) * cs;
      accQ_[ch] -= i64(x) * sn;
      phase_[ch] += cfg_.inc[ch];
    }
    if (++count_ < cfg_.block) return;
    count_ = 0;
    for (int ch = 0; ch < kChannels; ++ch) blockEnd(ch);
    head_ = (head_ + 1) % kWindow;
    if (filled_ < kWindow) ++filled_;
    if (++sinceUpdate_ >= kUpdate) {
      sinceUpdate_ = 0;
      if (filled_ == kWindow) solve();
    }
  }

 private:
  struct Entry {
    uint32_t phase;
    int32_t mag;
    int exp;
  };

  void blockEnd(int ch) {
    i64 bi = accI_[ch] >> kBlockShift, bq = accQ_[ch] >> kBlockShift;
    accI_[ch] = accQ_[ch] = 0;
    i64 s1i = bi + d1i_[ch][0] + d1i_[ch][1], s1q = bq + d1q_[ch][0] + d1q_[ch][1];
    d1i_[ch][1] = d1i_[ch][0];
    d1i_[ch][0] = bi;
    d1q_[ch][1] = d1q_[ch][0];
    d1q_[ch][0] = bq;
    i64 zi = s1i + d2i_[ch][0] + d2i_[ch][1], zq = s1q + d2q_[ch][0] + d2q_[ch][1];
    d2i_[ch][1] = d2i_[ch][0];
    d2i_[ch][0] = s1i;
    d2q_[ch][1] = d2q_[ch][0];
    d2q_[ch][0] = s1q;
    int l = std::min(redundantSignBits(zi, kWideBits), redundantSignBits(zq, kWideBits));
    i64 xi = (zi << l) >> (kWideBits - kCordicBits), xq = (zq << l) >> (kWideBits - kCordicBits);
    Polar pr = cordic(xi, xq);
    int32_t d = static_cast<int32_t>(wrapSigned(i64(pr.angle) - lastAngle_[ch], 16));
    lastAngle_[ch] = pr.angle;
    unwrapped_[ch] = static_cast<uint32_t>((unwrapped_[ch] + d) & ((1u << kPhaseBits) - 1));
    hist_[ch][head_] = {unwrapped_[ch], pr.mag >> kMagShift, l};
    if (ch % kHarmonics == 0 && onPhase) onPhase(ch / kHarmonics, pr.angle);
  }

  void solve() {
    for (int s = 0; s < kStrings; ++s) {
      i64 cents[kHarmonics];
      i128 weight[kHarmonics];
      int emin[kHarmonics];
      for (int h = 0; h < kHarmonics; ++h) fit(s * kHarmonics + h, cents[h], weight[h], emin[h]);
      int e = std::min(emin[0], emin[1]);
      i128 a0 = shift128(weight[0], 2 * (emin[0] - e)), a1 = shift128(weight[1], 2 * (emin[1] - e));
      int l = std::max(0, bitLength(std::max(a0, a1)) - kWeightBits);
      i64 w0 = static_cast<i64>(a0 >> l), w1 = static_cast<i64>(a1 >> l);
      i128 num = i128(w0) * cents[0] + i128(w1) * cents[1];
      i64 out = static_cast<i64>(divTrunc(num, w0 + w1));
      if (onResult) onResult({s, static_cast<int>(out), e});
    }
  }

  static i64 shiftDown(i64 v, int n) { return n >= 63 ? 0 : v >> n; }

  static i128 shift128(i128 v, int n) { return n >= 127 ? 0 : v >> n; }

  static int bitLength(i128 v) {
    int n = 0;
    while (v > 0) {
      v >>= 1;
      ++n;
    }
    return n;
  }

  void fit(int ch, i64& cents, i128& weight, int& emin) {
    int start = head_;
    emin = 63;
    for (int k = 0; k < kWindow; ++k) emin = std::min(emin, hist_[ch][(start + k) % kWindow].exp);
    i64 s0 = 0, s1 = 0, s2 = 0, sy = 0, sty = 0;
    uint32_t p0 = hist_[ch][start].phase;
    for (int k = 0; k < kWindow; ++k) {
      const Entry& en = hist_[ch][(start + k) % kWindow];
      i64 r = shiftDown(en.mag, en.exp - emin);
      i64 w = r * r;
      i64 t = 2 * k - (kWindow - 1);
      i64 y = wrapSigned(i64(en.phase) - p0, kPhaseBits);
      s0 += w;
      s1 += w * t;
      s2 += w * t * t;
      sy += w * y;
      sty += w * t * y;
    }
    i128 num = i128(s0) * sty - i128(s1) * sy;
    i128 den = i128(s0) * s2 - i128(s1) * s1;
    i64 q = static_cast<i64>(divTrunc(num * (i128(1) << kQuotientFrac), den));
    i64 a = static_cast<i64>(divTrunc((i128(s2) * sy - i128(s1) * sty) * (i128(1) << kQuotientFrac), den));
    i64 chi = 0;
    for (int k = 0; k < kWindow; ++k) {
      const Entry& en = hist_[ch][(start + k) % kWindow];
      i64 r = shiftDown(en.mag, en.exp - emin);
      i64 w = r * r;
      i64 t = 2 * k - (kWindow - 1);
      i64 y = wrapSigned(i64(en.phase) - p0, kPhaseBits);
      i64 res = ((y << kQuotientFrac) - a - q * t) >> kQuotientFrac;
      res = std::max<i64>(-kResidualMax, std::min<i64>(kResidualMax, res));
      chi += w * res * res;
    }
    i64 c = (q * i64(cfg_.scale[ch])) >> kScaleFrac;
    cents = std::max<i64>(-kCentsMax, std::min<i64>(kCentsMax, c));
    weight = divTrunc((den * i128(cfg_.weight[ch])) << kWeightShift, i128(chi) + 1);
  }

  Config cfg_;
  std::array<uint32_t, kChannels> phase_{};
  std::array<i64, kChannels> accI_{}, accQ_{};
  std::array<std::array<i64, 2>, kChannels> d1i_{}, d1q_{}, d2i_{}, d2q_{};
  std::array<uint32_t, kChannels> lastAngle_{}, unwrapped_{};
  std::array<std::array<Entry, kWindow>, kChannels> hist_{};
  uint32_t count_ = 0;
  int head_ = 0, filled_ = 0, sinceUpdate_ = 0;
};

}