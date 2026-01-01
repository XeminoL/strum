#include <cstdio>

#include "strum_model.hpp"

int main() {
  const auto& s = strum::sineTable();
  const auto& a = strum::atanTable();
  std::printf("function [15:0] quarter_sine;\n  input [7:0] i;\n  case (i)\n");
  for (int i = 0; i < 256; ++i) std::printf("    8'd%d: quarter_sine = 16'd%d;\n", i, s[i]);
  std::printf("    default: quarter_sine = 16'd0;\n  endcase\nendfunction\n\n");
  std::printf("function [15:0] atan_step;\n  input [3:0] i;\n  case (i)\n");
  for (int i = 0; i < strum::kCordicSteps; ++i) std::printf("    4'd%d: atan_step = 16'd%d;\n", i, a[i]);
  std::printf("    default: atan_step = 16'd0;\n  endcase\nendfunction");
  return 0;
}