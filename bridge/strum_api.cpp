#include <emscripten/emscripten.h>

#include <array>
#include <cstdint>
#include <memory>
#include <vector>

#include "Vstrum_core.h"
#include "strum_model.hpp"
#include "verilated.h"

namespace {

constexpr int kSettleCycles = 4;
constexpr int kMaxEvents = 4096;
constexpr int kEventWords = 4;

std::unique_ptr<VerilatedContext> context;
std::unique_ptr<Vstrum_core> dut;
std::vector<int32_t> events;
std::vector<int16_t> input;
int64_t samples = 0;
int64_t cycles = 0;

void tick() {
  dut->clk = 0;
  dut->eval();
  dut->clk = 1;
  dut->eval();
  ++cycles;
  if (dut->out_valid && events.size() < kMaxEvents * kEventWords) {
    events.push_back(dut->out_kind);
    events.push_back(dut->out_string);
    events.push_back(dut->out_kind ? static_cast<int16_t>(dut->out_value) : dut->out_value);
    events.push_back(dut->out_level);
  }
}

void write(int addr, uint32_t data) {
  dut->cfg_we = 1;
  dut->cfg_addr = addr;
  dut->cfg_data = data;
  tick();
  dut->cfg_we = 0;
}

}

extern "C" {

EMSCRIPTEN_KEEPALIVE int strum_start(double fs, double a4, double t0, double t1, double t2, double t3, double t4, double t5) {
  context = std::make_unique<VerilatedContext>();
  dut = std::make_unique<Vstrum_core>(context.get());
  std::array<double, strum::kStrings> targets = {t0, t1, t2, t3, t4, t5};
  for (auto& t : targets) t *= a4 / 440.0;
  strum::Config c = strum::makeConfig(fs, targets);
  dut->rst = 1;
  for (int i = 0; i < 4; ++i) tick();
  dut->rst = 0;
  for (int i = 0; i < strum::kChannels; ++i) write(i, c.inc[i]);
  for (int i = 0; i < strum::kChannels; ++i) write(12 + i, c.scale[i]);
  for (int i = 0; i < strum::kChannels; ++i) write(32 + i, c.weight[i]);
  write(24, c.block);
  events.clear();
  samples = cycles = 0;
  return static_cast<int>(c.block);
}

EMSCRIPTEN_KEEPALIVE int16_t* strum_input(int n) {
  input.resize(n);
  return input.data();
}

EMSCRIPTEN_KEEPALIVE int strum_run(int n) {
  events.clear();
  for (int i = 0; i < n; ++i) {
    dut->smp_data = static_cast<uint16_t>(input[i]);
    dut->smp_toggle ^= 1;
    for (int k = 0; k < kSettleCycles; ++k) tick();
    while (!dut->idle) tick();
    ++samples;
  }
  return static_cast<int>(events.size() / kEventWords);
}

EMSCRIPTEN_KEEPALIVE int32_t* strum_events() { return events.data(); }

EMSCRIPTEN_KEEPALIVE double strum_cycles() { return static_cast<double>(cycles); }

}