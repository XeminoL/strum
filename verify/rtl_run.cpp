#include <cstdio>
#include <cstdlib>
#include <memory>
#include <string>

#include "Vstrum_core.h"
#include "strum_model.hpp"
#include "verilated.h"
#include "wav.hpp"

namespace {

constexpr int kSettleCycles = 4;
constexpr long kStallLimit = 200000;

struct Bench {
  std::unique_ptr<Vstrum_core> dut = std::make_unique<Vstrum_core>();
  bool phases = false;
  size_t n = 0;
  long cycles = 0;

  void tick() {
    dut->clk = 0;
    dut->eval();
    dut->clk = 1;
    dut->eval();
    ++cycles;
    if (dut->out_valid) {
      if (dut->out_kind) std::printf("R %zu %d %d %d\n", n, dut->out_string, static_cast<int16_t>(dut->out_value), dut->out_level);
      else if (phases) std::printf("P %zu %d %u\n", n, dut->out_string, dut->out_value);
    }
  }

  void write(int addr, uint32_t data) {
    dut->cfg_we = 1;
    dut->cfg_addr = addr;
    dut->cfg_data = data;
    tick();
    dut->cfg_we = 0;
  }

  void configure(const strum::Config& c) {
    dut->rst = 1;
    for (int i = 0; i < 4; ++i) tick();
    dut->rst = 0;
    for (int i = 0; i < strum::kChannels; ++i) write(i, c.inc[i]);
    for (int i = 0; i < strum::kChannels; ++i) write(12 + i, c.scale[i]);
    for (int i = 0; i < strum::kChannels; ++i) write(32 + i, c.weight[i]);
    write(24, c.block);
  }

  void push(int16_t x) {
    dut->smp_data = static_cast<uint16_t>(x);
    dut->smp_toggle ^= 1;
    for (int i = 0; i < kSettleCycles; ++i) tick();
    long guard = 0;
    while (!dut->idle) {
      tick();
      if (++guard > kStallLimit) {
        std::fprintf(stderr, "stall at sample %zu\n", n);
        std::exit(1);
      }
    }
    if (dut->overflow) {
      std::fprintf(stderr, "fifo overflow at sample %zu\n", n);
      std::exit(1);
    }
  }
};

}

int main(int argc, char** argv) {
  if (argc < 2) {
    std::fprintf(stderr, "usage: rtl_run file.wav [channel] [phases]\n");
    return 2;
  }
  strum::Wav w = strum::readWav(argv[1]);
  int ch = argc > 2 ? std::atoi(argv[2]) : 0;
  Bench b;
  b.phases = argc > 3 && std::string(argv[3]) == "phases";
  b.configure(strum::openConfig(w.rate));
  for (b.n = 1; b.n <= w.frames(); ++b.n) b.push(w.at(b.n - 1, ch));
  std::fprintf(stderr, "cycles %ld samples %zu per sample %.2f\n", b.cycles, w.frames(), double(b.cycles) / w.frames());
  b.dut->final();
  return 0;
}