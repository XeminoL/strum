# Strum

<img src="shots/strum.gif" alt="" width="720">

Strum all six open strings once and each string tells you how many cents it is off. 

The tuner is a chip written in Verilog. The web page runs that chip's RTL, turned into WebAssembly by Verilator, one clock cycle at a time on your microphone.

<img src="shots/blocks.png" alt="" width="760">

For each string the chip mixes the sound down at the string's first and second harmonic and follows the phase across 0.8 s. The slope of that phase is how far off the string is. Since six strings ringing together interfere, the chip fits the slope with weights and trusts whichever harmonic fits more cleanly. 

Building it takes Python 3, g++, Icarus Verilog, Verilator and Emscripten, and Vivado for the FPGA numbers:

```
py do.py all
py do.py fpga
```

The test strums are built from the per-string pickup recordings in [GuitarSet](https://guitarset.weebly.com/) (CC BY 4.0).
