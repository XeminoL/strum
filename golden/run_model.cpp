#include <array>
#include <cstdio>
#include <cstdlib>
#include <sstream>
#include <string>

#include "strum_model.hpp"
#include "wav.hpp"

int main(int argc, char** argv) {
  if (argc < 2) {
    std::fprintf(stderr, "usage: run_model file.wav [channel] [phases|-] [f0,f1,f2,f3,f4,f5]\n");
    return 2;
  }
  strum::Wav w = strum::readWav(argv[1]);
  int ch = argc > 2 ? std::atoi(argv[2]) : 0;
  bool phases = argc > 3 && std::string(argv[3]) == "phases";
  strum::Config cfg = strum::openConfig(w.rate);
  if (argc > 4) {
    std::array<double, strum::kStrings> t{};
    std::stringstream ss(argv[4]);
    std::string item;
    for (int s = 0; s < strum::kStrings && std::getline(ss, item, ','); ++s) t[s] = std::stod(item);
    cfg = strum::makeConfig(w.rate, t);
  }
  strum::Core core(cfg);
  size_t n = 0;
  core.onResult = [&](const strum::Result& r) { std::printf("R %zu %d %d %d\n", n, r.string, r.cents, r.level); };
  if (phases) core.onPhase = [&](int s, uint32_t a) { std::printf("P %zu %d %u\n", n, s, a); };
  for (n = 1; n <= w.frames(); ++n) core.push(w.at(n - 1, ch));
  return 0;
}