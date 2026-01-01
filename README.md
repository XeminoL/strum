# Strum

<img src="shots/strum.gif" alt="A recorded strum plays and each of the six strings settles on how many cents it is off" width="720">

Strum all six open strings once and each string tells you how many cents it is off. You don't have to pluck them one at a time.

The tuner is a chip written in Verilog. The web page runs that chip's RTL, turned into WebAssembly by Verilator, one clock cycle at a time on your microphone, and the sound never leaves the page.

<img src="shots/blocks.png" alt="Block diagram: sample input, mixer, block sum, normalize, CORDIC angle, history RAM, least-squares solver, harmonic combine" width="760">

For each string the chip mixes the sound down at the string's first and second harmonic and follows the phase across 0.8 s. The slope of that phase is how far off the string is. Since six strings ringing together interfere, the chip fits the slope with weights and trusts whichever harmonic fits more cleanly. All twelve channels share a single datapath, and one shift-and-add multiplier and divider do the slow arithmetic.

`golden/` holds a C++ model of the chip, and the RTL matches it bit for bit on every test file. `study/` holds the float reference and the scripts that build and score the test strums.

Building it takes Python 3, g++, Icarus Verilog, Verilator and Emscripten, and Vivado for the FPGA numbers:

```
py do.py all
py do.py fpga
```

The page is live at https://xeminol.github.io/strum/. To run it locally, serve `browser/` from any static file server.

The test strums are built from the per-string pickup recordings in [GuitarSet](https://guitarset.weebly.com/) (CC BY 4.0).